#include <rados/librados.h>

#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int check(const char *operation, int rc)
{
    if (rc < 0)
        fprintf(stderr, "%s: %s (%d)\n", operation, strerror(-rc), rc);
    return rc < 0;
}

int main(int argc, char **argv)
{
    if (argc != 5 && argc != 6) {
        fprintf(stderr, "usage: %s CONFIG CLIENT POOL OBJECT [KEYRING]\n", argv[0]);
        return EXIT_FAILURE;
    }

    const char *object = argv[4];
    const unsigned char payload[] = {0x00, 0x01, 0x7f, 0x80, 0xff, 0x00, 0x42};
    unsigned char received[sizeof(payload) + 1];
    rados_t cluster = NULL;
    rados_ioctx_t io = NULL;
    int cleanup = 0;
    int status = EXIT_FAILURE;
    int rc;

    if (check("rados_create2", rados_create2(&cluster, "ceph", argv[2], 0)))
        return status;
    if (check("rados_conf_read_file", rados_conf_read_file(cluster, argv[1])))
        goto out;
    if (argc == 6 && check("keyring", rados_conf_set(cluster, "keyring", argv[5])))
        goto out;
    if (check("client_mount_timeout", rados_conf_set(cluster, "client_mount_timeout", "30")) ||
        check("rados_mon_op_timeout", rados_conf_set(cluster, "rados_mon_op_timeout", "30")) ||
        check("rados_osd_op_timeout", rados_conf_set(cluster, "rados_osd_op_timeout", "30")))
        goto out;
    if (check("rados_connect", rados_connect(cluster)))
        goto out;
    if (check("rados_ioctx_create", rados_ioctx_create(cluster, argv[3], &io)))
        goto out;
    printf("Connected to pool %s as %s; testing object %s\n", argv[3], argv[2], object);
    fflush(stdout);

    /* Create exclusively so even a name collision cannot overwrite an existing object. */
    rados_write_op_t write = rados_create_write_op();
    if (!write) {
        fputs("rados_create_write_op: allocation failed\n", stderr);
        goto out;
    }
    rados_write_op_create(write, LIBRADOS_CREATE_EXCLUSIVE, NULL);
    rados_write_op_write_full(write, (const char *)payload, sizeof(payload));
    rc = rados_write_op_operate(write, io, object, NULL, 0);
    rados_release_write_op(write);
    /* An operation that timed out may still have created the object. */
    cleanup = rc != -EEXIST;
    if (check("write", rc))
        goto out;

    rc = rados_read(io, object, (char *)received, sizeof(received), 0);
    if (check("read", rc))
        goto out;
    if (rc != (int)sizeof(payload) || memcmp(payload, received, sizeof(payload)) != 0) {
        fprintf(stderr, "read returned %d bytes; data or length mismatch\n", rc);
        goto out;
    }
    if (check("delete", rados_remove(io, object)))
        goto out;
    cleanup = 0;

    rc = rados_read(io, object, (char *)received, sizeof(received), 0);
    if (rc != -ENOENT) {
        fprintf(stderr, "read after delete returned %d, expected -ENOENT\n", rc);
        goto out;
    }
    puts("PASS: write, binary read, delete, and absence verified");
    status = EXIT_SUCCESS;

out:
    if (cleanup) {
        rc = rados_remove(io, object);
        if (rc != -ENOENT && check("cleanup", rc))
            fprintf(stderr, "Object %s may remain in pool %s\n", object, argv[3]);
    }
    if (io)
        rados_ioctx_destroy(io);
    rados_shutdown(cluster);
    return status;
}
