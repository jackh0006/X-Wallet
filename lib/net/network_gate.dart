/// In-process network stop gate for wallet-owned HTTP clients.
/// This cannot stop traffic from other processes or retract sent data.
class NetworkGate {
  NetworkGate._();
  static bool coldOrTransitioning = false;
  static final Set<void Function()> _closers = {};

  static void register(void Function() close) {
    _closers.add(close);
    if (coldOrTransitioning) close();
  }

  static void unregister(void Function() close) => _closers.remove(close);

  /// Blocks new clients and asks every registered client to close immediately.
  static void enterCold() {
    coldOrTransitioning = true;
    for (final close in List<void Function()>.of(_closers)) {
      try {
        close();
      } catch (_) {
        // Continue closing the remaining clients; device-level isolation is
        // still needed if an implementation cannot close its socket.
      }
    }
  }
}
