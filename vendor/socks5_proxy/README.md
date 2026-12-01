# X Wallet SOCKS5 TCP client

The upstream source is the pub.dev `socks5_proxy` 2.1.2 archive. Its SHA-256 matched the original X Wallet lockfile before extraction.

```text
a4b95506cbd962fa403e862777432671d36511230c4aedd125a28ddb922e6399
```

This directory contains the TCP client and its required sources under the upstream MIT license. The wallet patch rejects a domain-form bound address before reading its name. The byte reader accepts numeric replies. The optional TLS proxy connection uses standard certificate validation, and proxy descriptions omit credentials. The retained source was formatted with Dart. Server and UDP implementations are omitted.

Dependency updates must preserve the hostname-reply regression in `test/socks_reply_test.dart`.
