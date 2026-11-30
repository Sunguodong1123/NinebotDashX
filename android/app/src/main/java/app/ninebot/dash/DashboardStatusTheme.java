package app.ninebot.dash;

/** Selects the instrument's own day/night colors from successive video samples. */
final class DashboardStatusTheme {
    static final int BOARD=0x23, COMMAND=0x06, REGISTER=0xf7;
    static final long SAMPLE_INTERVAL=1000;
    private static final long SAMPLE_LIFETIME=2000, CHANGE_DELAY=2000;

    enum Mode {
        DAY, NIGHT;

        byte[] payload() {
            return new byte[]{1,0,(byte)(this==NIGHT?1:0),0};
        }
    }

    private Mode sent, candidate;
    private long lastSample=-1, candidateSince;

    static int luminance(int argb) {
        return (54*((argb>>>16)&255)+183*((argb>>>8)&255)+19*(argb&255))>>>8;
    }

    void observe(int luminance,long sampledAt) {
        if(sampledAt<=lastSample)return;
        if(lastSample>=0&&sampledAt-lastSample>SAMPLE_LIFETIME)candidate=null;
        lastSample=sampledAt;
        Mode wanted;
        if(sent==null)wanted=luminance<132?Mode.NIGHT:Mode.DAY;
        else if(luminance<=112)wanted=Mode.NIGHT;
        else if(luminance>=152)wanted=Mode.DAY;
        else wanted=sent;
        if(wanted==sent){
            candidate=null;
        }else if(wanted!=candidate){
            candidate=wanted;
            candidateSince=sampledAt;
        }
    }

    Mode pending(long now) {
        if(candidate==null||now<lastSample||now-lastSample>SAMPLE_LIFETIME)return null;
        return sent==null||lastSample-candidateSince>=CHANGE_DELAY?candidate:null;
    }

    void sent(Mode mode) {
        sent=mode;
        candidate=null;
    }

    void reset() {
        sent=null;
        candidate=null;
        lastSample=-1;
    }
}
