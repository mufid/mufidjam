# mufidjam

Two-hours Hacks from [Async Cafe Workshop](https://connpass.com/event/390663/).

A multiplayer whiteboard application built with Ruby and tldraw. The backend uses Falcon with async-websocket to handle real-time WebSocket connections, synchronizing drawing state and cursor presence across all participants in a room. The frontend is a React app powered by tldraw v4.

To run locally, install dependencies and build the frontend: `cd frontend && npm install && npm run build && cd ..`, then start the server with `bundle exec falcon host` and open http://localhost:9292. The app is deployed via Kamal to `mufidjam.apps.skyandmurmur.com` using a local Docker registry and Let's Encrypt for TLS. Deploy with `kamal deploy`.

## OpenZiti

The app can also host the OpenZiti service `mufidjam`, next to its normal port, through the [ziti](https://rubygems.org/gems/ziti) gem. Set `ZITI_IDENTITY_BASE64` to the base64 of an enrolled identity file:

```sh
ZITI_IDENTITY_BASE64=$(openssl base64 -A -in mufidjam-host.json) bundle exec falcon host
```

- Without the variable, or with an empty one, the app does not use Ziti.
- When Ziti fails, the app logs `Not reachable over Ziti`, keeps serving its normal port, and tries again every minute.
- In production the variable comes from `.kamal/secrets`. Kamal stops the deploy when it is missing there. It is base64 because Kamal changes the backslashes of raw JSON.
- Do not set `ZITI_LOG` in production. At higher levels libziti logs the identity with its private key.
- Ziti clients open http://mufidjam.ziti.skyandmurmur.com, on port 80. Ziti encrypts the connection, but the browser sees plain HTTP, so copy and paste of shapes does not work there. HTTPS would need a certificate and a tldraw license for that name.

## Tests

`bundle exec rake test`. The tests that need a Ziti network start a local one with the `ziti` CLI, and are skipped when it is not installed.
