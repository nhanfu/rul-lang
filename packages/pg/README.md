# pg: the PostgreSQL wire protocol

A package (`package.toml`, no capability), protocol 3.0, learn-from-blood L. It opens no socket: the program moves the
bytes, and the package reads the server's messages and builds the client's. The API is in the header of `pg.rux`.

Read: authentication requests, row descriptions, data rows, errors and notices, ready-for-query, and the body of any
other message. A malformed message gives -1. Built: any message, byte by byte (startup, query, terminate, password,
extended protocol).

`sh rux/check_libs.sh pg` runs the tests of `tests/` with `rul test`: 4000 random messages that the test encodes
itself, the malformed ones, the client's messages, and one `@proved` test that has the proof kernel accept the package.

## Not done

SCRAM-SHA-256 and MD5 authentication (a server has to allow `trust` or `password`), TLS, COPY, a connection pool.
