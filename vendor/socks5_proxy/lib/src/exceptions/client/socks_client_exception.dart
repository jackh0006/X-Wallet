import '../../client/socks_tcp_client.dart';

/// Exception thrown by [SocksTCPClient].
abstract class SocksClientException implements Exception {
  const SocksClientException();

  String get message;

  @override
  String toString() => '[$runtimeType]: $message';
}
