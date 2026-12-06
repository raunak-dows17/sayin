# Test vectors

`envelope-v1.json` is a frozen Sayin v1 envelope shared by the Dart and Node
test suites. The Dart suite opens it with `EnvelopeService`; the Node suite
verifies the Ed25519 signature and decrypts both the content-key wrap and the
payload with `node:crypto`.

The private key in this fixture is intentionally public test material. Never
use these keys, or any value from this directory, in a real device or
deployment.
