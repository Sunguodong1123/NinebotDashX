package app.ninebot.dash;

public final class AutoProjectionRegression {
    private static void check(boolean passed, String description) {
        if (!passed) throw new AssertionError(description);
    }

    public static void main(String[] args) {
        String peer = "08:12:34:AB:CD:EF";
        String samePeer = "08:12:34:ab:cd:ef";
        String otherPeer = "08:12:34:AB:CD:01";
        check(AutoProjectionGate.evaluate("", "", true, true) == AutoProjectionGate.Decision.WAIT,
              "automatic projection requires an explicitly selected instrument");
        check(AutoProjectionGate.evaluate(peer, "", false, true) == AutoProjectionGate.Decision.WAIT,
              "stale route information cannot start projection without the selected group");
        check(AutoProjectionGate.evaluate(peer, "", true, false) == AutoProjectionGate.Decision.WAIT,
              "wait for the selected group to obtain an address");
        check(AutoProjectionGate.evaluate(peer, "", true, true) == AutoProjectionGate.Decision.START,
              "start projection when the selected group has a usable route");
        check(AutoProjectionGate.evaluate(peer, otherPeer, true, true) == AutoProjectionGate.Decision.START,
              "stopping another instrument does not suppress a new instrument");
        check(AutoProjectionGate.evaluate(peer, samePeer, true, false) == AutoProjectionGate.Decision.WAIT,
              "an address change within the group preserves manual stop suppression");
        check(AutoProjectionGate.evaluate(peer, samePeer, true, true) == AutoProjectionGate.Decision.WAIT,
              "a handled group cannot start projection twice");
        check(AutoProjectionGate.evaluate(peer, samePeer, false, false) == AutoProjectionGate.Decision.CLEAR,
              "a confirmed disconnect allows the selected instrument to start again");
        check(AutoProjectionGate.evaluate(peer, otherPeer, false, false) == AutoProjectionGate.Decision.WAIT,
              "only disconnecting the handled instrument clears the latch");
        System.out.println("PASS · automatic projection connection and stop rules.");
    }
}
