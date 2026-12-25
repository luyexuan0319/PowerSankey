#ifndef TELEMETRY_MATH_H
#define TELEMETRY_MATH_H
#include <math.h>
#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>
#include <string.h>

static inline double sane(double value, double lo, double hi) {
    return isfinite(value) && value >= lo && value <= hi ? value : NAN;
}
static inline double firstReading(double a, double b) {
    return isfinite(a) ? a : b;
}
static inline double milliwatts(double n) { return n / 1000.0; }
// IOKit sometimes serializes signed 32/64-bit firmware properties as unsigned.
static inline double signedRegistryValue(double n, uint64_t bits) {
    if (n > 2147483647.0) {
        if (bits <= UINT32_MAX) return (double)(int32_t)(uint32_t)bits;
        return (double)(int64_t)bits;
    }
    return n;
}
static inline uint32_t fourCC(const char *key) {
    return ((uint32_t)(unsigned char)key[0] << 24) | ((uint32_t)(unsigned char)key[1] << 16)
         | ((uint32_t)(unsigned char)key[2] << 8) | (uint32_t)(unsigned char)key[3];
}
static inline double decodeSMC(uint32_t type, const unsigned char *b, size_t count) {
    if (type == fourCC("flt ") && count == 4) {
        uint32_t bits = (uint32_t)b[0] | ((uint32_t)b[1] << 8) | ((uint32_t)b[2] << 16) | ((uint32_t)b[3] << 24);
        float v; memcpy(&v, &bits, sizeof v);
        return isfinite(v) ? v : NAN;
    }
    if (type == fourCC("ioft") && count == 8) {
        uint64_t v = 0;
        for (unsigned i = 0; i < 8; ++i) v |= (uint64_t)b[i] << (8*i);
        return (double)v / 65536.0;
    }
    if (count != 2) return NAN;
    uint16_t u = (uint16_t)((uint16_t)b[0] << 8 | b[1]);
    int16_t s = (int16_t)u;
    if (type == fourCC("ui16")) return u;
    if (type == fourCC("si16")) return s;
    if (type == fourCC("sp78")) return (double)s / 256;
    if (type == fourCC("sp87")) return (double)s / 128;
    if (type == fourCC("sp96")) return (double)s / 64;
    if (type == fourCC("fpe2")) return (double)u / 4;
    return NAN;
}
// positive = charging; negative = discharging. Inputs: mA and mV.
static inline double batteryVI(double ma, double mv) {
    ma = sane(ma, -30000, 30000);
    mv = sane(mv, 1000, 25000);
    return sane(ma * mv / 1000000.0, -450, 450);
}
static inline double energyWatts(int64_t delta, double joulesPerTick, double seconds) {
    if (delta < 0 || !isfinite(joulesPerTick) || joulesPerTick <= 0 || seconds < .2 || seconds > 12) return NAN;
    return sane((double)delta * joulesPerTick / seconds, 0, 700);
}
// The SMC power rails refresh once a second and describe the second before, while
// IOReport energy is current. Subtracting them directly turns every load change into
// "unmetered" watts. Compare equal spans instead, with the chip span one second older.
// Measured on M4; where a Mac has no such delay the longer mean still reduces the noise.
#define PF_RAIL_DELAY 1.0
#define PF_POWER_SPAN 5.0
#define PF_MIN_SPAN 0.2
typedef struct { size_t from, to; double railsFrom; } PFWindow;
static inline size_t nearestTime(const double *t, size_t n, double want) {
    size_t best = 0;
    for (size_t i = 1; i < n; ++i) if (fabs(t[i]-want) < fabs(t[best]-want)) best = i;
    return best;
}
// Ascending snapshot times. Right after opening, use what exists without the delay.
static inline bool alignWindow(const double *t, size_t n, PFWindow *out) {
    if (n < 2) return false;
    const double now = t[n-1];
    size_t to = nearestTime(t, n, now-PF_RAIL_DELAY);
    if (now-PF_RAIL_DELAY-t[0] < PF_MIN_SPAN || t[to]-t[0] < PF_MIN_SPAN) to = n-1;
    size_t from = nearestTime(t, to+1, t[to]-PF_POWER_SPAN);
    if (t[to]-t[from] < PF_MIN_SPAN) return false;
    *out = (PFWindow){from, to, t[from]+(now-t[to])};
    return true;
}
// Time-weighted; each reading stands for the interval that ends with it. A rail that
// is unreadable now stays unknown rather than being filled in from its past.
static inline double meanSince(const double *t, const double *v, size_t n, double since) {
    if (!n || !isfinite(v[n-1])) return NAN;
    double sum = 0, weight = 0;
    for (size_t i = 1; i < n; ++i) {
        double w = t[i]-fmax(t[i-1], since);
        if (w > 0 && isfinite(v[i])) { sum += v[i]*w; weight += w; }
    }
    return weight > 0 ? sum/weight : v[n-1];
}
typedef struct {
    double adapter, battery, system;
    bool estimatedSystem, conflict;
    unsigned crossCheckedSource;
} PFBudget;

static inline PFBudget selectBudget(
    bool hasBattery, int plugged, double smcAdapter, double smcBattery,
    double pmuAdapter, double pmuBattery, double pmuSystem, double smcSystem, double viBattery
) {
    PFBudget v = {NAN, NAN, NAN, false, false, 0};
    smcAdapter = sane(smcAdapter, 0, 700); pmuAdapter = sane(pmuAdapter, 0, 700);
    pmuSystem = sane(pmuSystem, 0, 700); smcSystem = sane(smcSystem, 0, 700);
    smcBattery = sane(smcBattery, -450, 450); pmuBattery = sane(pmuBattery, -450, 450);
    viBattery = sane(viBattery, -450, 450);
    if (!hasBattery) {
        v.system = firstReading(smcSystem > 0 ? smcSystem : NAN, pmuSystem);
        if (plugged != 0) v.adapter = firstReading(smcAdapter > 0 ? smcAdapter : NAN, pmuAdapter > 0 ? pmuAdapter : NAN);
        return v;
    }
    if (plugged == 0) {
        // Do not display a stale AC/charge direction just after unplugging.
        bool staleAC=isfinite(pmuAdapter)&&pmuAdapter>.12;
        pmuBattery = !staleAC ? pmuBattery : NAN;
        v.adapter = 0;
        v.battery = firstReading(smcBattery < -.009 ? smcBattery : NAN,
                    firstReading(viBattery < -.009 ? viBattery : NAN, pmuBattery < -.009 ? pmuBattery : NAN));
        v.conflict=!isfinite(v.battery)&&(staleAC||smcBattery>.12||viBattery>.12||pmuBattery>.12);
        if (!isfinite(v.battery) && !v.conflict) {
            double near=firstReading(smcBattery,firstReading(viBattery,pmuBattery));
            if(isfinite(near)&&fabs(near)<.009)v.battery=near;
        }
        if (v.battery<-.009) { v.system = -v.battery; v.estimatedSystem = true; }
        else if(!v.conflict) v.system=firstReading((pmuAdapter<=.02&&pmuSystem>0)?pmuSystem:NAN,smcSystem>0?smcSystem:NAN);
        return v;
    }
    bool pmuCoherent=isfinite(pmuAdapter)&&isfinite(pmuBattery)&&isfinite(pmuSystem)
        &&(pmuAdapter>.02||pmuBattery<-.02)
        &&fabs(pmuAdapter-pmuBattery-pmuSystem)<=fmax(.25,pmuSystem*.02);
    bool smcCoherent=isfinite(smcAdapter)&&isfinite(smcBattery)&&smcAdapter-smcBattery>.02;
    // A stale zero against a positive rail (or opposed battery directions) means the
    // sources disagree. Preserve an agreeing component or an independent load, not a guessed sum.
    bool inputConflict=pmuCoherent&&smcCoherent
       &&((smcAdapter<=.04&&pmuAdapter>.8)||(pmuAdapter<=.04&&smcAdapter>.8));
    bool batteryConflict=pmuCoherent&&smcCoherent
       && ((smcBattery<-.8&&pmuBattery>.8)||(smcBattery>.8&&pmuBattery<-.8));
    if(inputConflict||batteryConflict){
        v.conflict=true;
        v.adapter=inputConflict?NAN:firstReading(smcAdapter,pmuAdapter);
        v.battery=batteryConflict||fabs(smcBattery-pmuBattery)>.8?NAN:smcBattery;
        v.system=firstReading(smcSystem>0?smcSystem:NAN,pmuSystem>0?pmuSystem:NAN);
        return v;
    }
    // On some firmware a stale zero (or stale battery magnitude) from the
    // SMC still passes its algebraic check. Resolve only two genuinely different
    // readings of the same external supply, when exactly one is supported by
    // independent PSTR and a separate battery-current reading doesn't disagree.
    if(plugged==1&&pmuCoherent&&smcCoherent&&
       fabs(smcAdapter-pmuAdapter)<=fmax(.25,fmax(smcAdapter,pmuAdapter)*.02)&&
       fabs(smcBattery-pmuBattery)>=.75){
        double smcLoad=smcAdapter-smcBattery;
        const bool hasAnchor=isfinite(smcSystem)&&smcSystem>.001;
        const double anchorTolerance=fmax(.25,smcSystem*.02);
        const double pmuError=fabs(pmuSystem-smcSystem),smcError=fabs(smcLoad-smcSystem);
        const bool pmuAligned=hasAnchor&&pmuError<=anchorTolerance&&
            smcError>fmax(anchorTolerance+.20,pmuError+.35);
        const bool smcAligned=hasAnchor&&smcError<=anchorTolerance&&
            pmuError>fmax(anchorTolerance+.20,smcError+.35);
        double candidate=pmuAligned?pmuBattery:smcAligned?smcBattery:NAN;
        bool compatible=!isfinite(viBattery)||(isfinite(candidate)&&
            fabs(viBattery-candidate)<=fmax(.5,fabs(candidate)*.08));
        v.adapter=pmuAligned&&compatible?pmuAdapter:smcAdapter;
        v.system=hasAnchor?smcSystem:NAN;
        if(isfinite(candidate)&&compatible){
            v.battery=candidate;
            v.crossCheckedSource=pmuAligned?1:2;
        }
        return v; // Irreconcilable split remains unknown; no battery watts are inferred.
    }
    if(smcCoherent){
        v.adapter=smcAdapter; v.battery=smcBattery;
        v.system=smcAdapter-smcBattery; v.estimatedSystem=true;
        return v;
    }
    if(pmuCoherent){
        v.adapter=pmuAdapter; v.battery=pmuBattery; v.system=pmuSystem;
        return v;
    }
    // Finite nonzero PMU input is stronger than a zero-valued fallback when a budget is incomplete.
    v.adapter=firstReading(smcAdapter>.04?smcAdapter:NAN,firstReading(pmuAdapter,smcAdapter));
    v.battery=firstReading(smcBattery,firstReading(viBattery,pmuBattery));
    v.system=firstReading(pmuSystem>0?pmuSystem:NAN,smcSystem>0?smcSystem:NAN);
    return v;
}
typedef struct { unsigned source,count; } PFCrossCheck;
static inline double confirmCrossCheckedBattery(PFCrossCheck *state,PFBudget budget,bool sourceChanged) {
    if(sourceChanged||budget.conflict||!budget.crossCheckedSource){
        *state=(PFCrossCheck){0};
        return sourceChanged&&budget.crossCheckedSource?NAN:budget.battery;
    }
    if(state->source!=budget.crossCheckedSource){
        *state=(PFCrossCheck){budget.crossCheckedSource,1};
        return NAN;
    }
    if(state->count<2)state->count++;
    return state->count>=2?budget.battery:NAN;
}
// Debounce only classifications; never average or invent watts. Labels and bands
// always use the current sample and cannot show a direction opposite to it.
typedef struct { int stable, candidate; unsigned count; bool initialized; } PFBatteryDirection;
static inline double stabilizeBattery(PFBatteryDirection *st, double w, bool reset){
    if(reset||!isfinite(w)){*st=(PFBatteryDirection){0}; if(!isfinite(w))return NAN;}
    if (!st->initialized) {
        st->initialized=true;
        if(fabs(w)>=.8) st->stable=w>0?1:-1;
    }
    int want=w>=.12?1:w<=-.12?-1:0;
    if(st->stable!=0&&w*st->stable>=.075&&want==0)want=st->stable;
    if(want==st->stable){st->count=0;return st->stable;}
    if(want!=st->candidate){st->candidate=want;st->count=0;}
    if(++st->count>=2){st->stable=want;st->count=0;}
    return st->stable;
}
#endif
