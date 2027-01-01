# Live sample

A server, on the JVM or native Linux, whose documents are composed from a
[SpacetimeDB](https://spacetimedb.com) database. Not published.

- `GET /sessions` answers with the document as it is now, an `.rc` file any player opens.
- A WebSocket to `/sessions` follows it: the whole document, then a changeset for each change, as
  [`RC_STREAM.md`](../../docs/design/RC_STREAM.md) describes. Tapping a card votes in the database.
- `/sessions/{room}` is one room's document, with a subscription of its own.

The players hold no credentials for the database and know nothing of its rows.

| File | What it does |
| --- | --- |
| `LiveRows` | A query's rows as snapshot state, for the screen to read |
| `LiveDocuments` | One composed document per path, opened when asked for and stopped when nobody follows it |
| `SpacetimeSessionStore` | The database's messages. Another database is another `SessionStore` |
| `SessionsScreen` | The content |
| `SessionsServer` | The two routes |

`LiveRows` and `LiveDocuments` know nothing of this database. They are here, not in a published
module, until other servers have shown what they should be: copy them.

```sh
./gradlew :rc-creation-live-sample:linkReleaseExecutableLinuxX64
rc-creation/live-sample/build/bin/linuxX64/releaseExecutable/rc-creation-live-sample.kexe \
  ws://127.0.0.1:3000/v1/database/live-sessions 8080
```

The database has a public `session` table of `id: u32` (the key), `title: string`, `room: string`,
`votes: u32` and `live: bool`, in that order, and a `vote(id: u32)` reducer. It listens on this
machine only, and has no sign-in: anyone who reaches it can vote.
