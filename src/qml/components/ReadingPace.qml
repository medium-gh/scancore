import QtQuick

// How fast a chapter is being read, its breaks left out: with it, what is
// left of the chapter can be told in minutes.
QtObject {
    id: pace
    // Seconds the whole chapter takes at this pace; 0: not known yet.
    property real whole: 0
    property string unit
    property real from: 0
    property real spent: 0
    property double last: 0

    // At `percent` (0..1) of the chapter `key` now.
    function moved(key, percent) {
        const now = Date.now()
        if (key !== unit) {
            unit = key
            from = percent
            spent = 0
            whole = 0
            last = now
            return
        }
        // (A minute on one spot is a break.)
        spent += Math.min(60, Math.max(0, now - last) / 1000)
        last = now
        whole = spent >= 15 && percent - from >= 0.05 ? Math.min(10800, Math.round(spent / (percent - from))) : 0
    }
}
