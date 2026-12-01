package app.ninebot.dash;

/** Keeps one automatic projection attempt per connection to the selected instrument. */
final class AutoProjectionGate {
    static final String ENABLED_KEY = "autoProjection";
    static final String HANDLED_PEER_KEY = "autoProjectionHandledPeer";

    enum Decision { WAIT, CLEAR, START }

    static Decision evaluate(String selectedPeer, String handledPeer, boolean selectedGroup, boolean routeReady) {
        if (selectedPeer == null || selectedPeer.isEmpty()) return Decision.WAIT;

        boolean handled = selectedPeer.equalsIgnoreCase(handledPeer);
        if (!selectedGroup) return handled ? Decision.CLEAR : Decision.WAIT;

        return routeReady && !handled ? Decision.START : Decision.WAIT;
    }
}
