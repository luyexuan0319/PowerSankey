#include "../Sources/TelemetryMath.h"
#include <assert.h>
#include <stdio.h>
#define CLOSE(a,b) assert(fabs((a)-(b)) < 0.0001)
int main(void) {
    const unsigned char littleFloat[] = {0,0,0x48,0x42};
    const unsigned char negativeMA[] = {0xf8,0x30};
    const unsigned char voltage[] = {0x2e,0xe0};
    const unsigned char ioft[] = {0x00,0x40,0x05,0,0,0,0,0};
    CLOSE(decodeSMC(fourCC("ioft"), ioft, 8), 5.25);
    CLOSE(decodeSMC(fourCC("flt "), littleFloat, 4), 50);
    CLOSE(decodeSMC(fourCC("si16"), negativeMA, 2), -2000);
    CLOSE(batteryVI(decodeSMC(fourCC("si16"), negativeMA, 2), decodeSMC(fourCC("ui16"), voltage, 2)), -24);
    assert(isnan(decodeSMC(fourCC("ui16"), voltage, 1)));
    assert(isnan(decodeSMC(fourCC("????"), voltage, 2)));
    assert(isnan(batteryVI(2000, 0)));
    CLOSE(signedRegistryValue(4294965296.0, 4294965296ULL), -2000);
    CLOSE(signedRegistryValue((double)UINT64_MAX, UINT64_MAX-1999), -2000);
    CLOSE(energyWatts(7000, 1e-3, 2), 3.5);
    CLOSE(energyWatts(7000000000, 1e-9, 2), 3.5);
    assert(isnan(energyWatts(-1, 1e-3, 2)));
    assert(isnan(energyWatts(7000, 1e-3, 100)));
    PFBudget b = selectBudget(true,1,83.79,-40.7,89,-10,99,100,NAN);
    CLOSE(b.system,124.49); assert(b.estimatedSystem);
    b = selectBudget(true,1,52,22,NAN,NAN,NAN,NAN,NAN);
    CLOSE(b.system,30); CLOSE(b.battery,22);
    b = selectBudget(true,0,80,4,80,5,75,11,-12);
    CLOSE(b.system,12); CLOSE(b.adapter,0); CLOSE(b.battery,-12);
    b = selectBudget(true,1,NAN,NAN,38,7,31,24,NAN);
    CLOSE(b.system,31); assert(!b.estimatedSystem);
    b = selectBudget(true,1,NAN,NAN,38,7,24,40,NAN);
    CLOSE(b.system,24); assert(!b.estimatedSystem);
    b = selectBudget(false,1,0,NAN,NAN,NAN,NAN,22,NAN);
    CLOSE(b.system,22); assert(isnan(b.adapter)); assert(isnan(b.battery));
    b = selectBudget(true,0,NAN,NAN,80,5,75,NAN,4);
    assert(isnan(b.system) && isnan(b.battery) && b.adapter == 0);
    assert(b.conflict);
    b=selectBudget(true,1,0,-4,24,0,24,24,-4);
    assert(b.conflict&&isnan(b.adapter)&&isnan(b.battery)); CLOSE(b.system,24);
    // A repeatable zero can mask known charging; PSTR distinguishes the
    // otherwise plausible budgets without reverse-engineering battery watts.
    b=selectBudget(true,1,36,0,36,21.2,14.8,14.8,NAN);
    const PFBudget anchoredPMU=b;
    CLOSE(b.battery,21.2);CLOSE(b.system,14.8);assert(!b.estimatedSystem&&b.crossCheckedSource==1);
    b=selectBudget(true,1,36,21.2,36,0,36,14.8,NAN);
    const PFBudget anchoredSMC=b;
    CLOSE(b.battery,21.2);CLOSE(b.system,14.8);assert(!b.estimatedSystem&&b.crossCheckedSource==2);
    b=selectBudget(true,1,36,0,36,21.2,14.8,NAN,NAN);
    assert(isnan(b.battery)&&isnan(b.system));CLOSE(b.adapter,36);
    b=selectBudget(true,1,36,0,36,21.2,14.8,14.8,0);
    assert(isnan(b.battery));CLOSE(b.system,14.8);
    b=selectBudget(true,1,36,0,36,21.2,14.8,36.0,0);
    CLOSE(b.battery,0);CLOSE(b.system,36);assert(b.crossCheckedSource==2);
    b=selectBudget(true,1,36,-6,36,6,30,30,6);
    assert(b.conflict&&isnan(b.battery)&&!b.crossCheckedSource);
    PFCrossCheck check={0};
    assert(isnan(confirmCrossCheckedBattery(&check,anchoredPMU,false)));
    CLOSE(confirmCrossCheckedBattery(&check,anchoredPMU,false),21.2);
    assert(isnan(confirmCrossCheckedBattery(&check,anchoredSMC,false)));
    CLOSE(confirmCrossCheckedBattery(&check,anchoredSMC,false),21.2);
    assert(isnan(confirmCrossCheckedBattery(&check,anchoredSMC,true)));
    assert(isnan(confirmCrossCheckedBattery(&check,anchoredSMC,false)));
    CLOSE(confirmCrossCheckedBattery(&check,anchoredSMC,false),21.2);
    PFBatteryDirection state={0};
    CLOSE(stabilizeBattery(&state,.05,false),0);
    CLOSE(stabilizeBattery(&state,-.05,false),0);
    CLOSE(stabilizeBattery(&state,.05,false),0);
    CLOSE(stabilizeBattery(&state,.16,false),0);
    CLOSE(stabilizeBattery(&state,.18,false),1);
    CLOSE(stabilizeBattery(&state,.085,false),1);
    CLOSE(stabilizeBattery(&state,.01,false),1);
    CLOSE(stabilizeBattery(&state,-.05,false),0);
    assert(isnan(stabilizeBattery(&state,NAN,true)));
    CLOSE(stabilizeBattery(&state,-1,false),-1);
    // Power window: opening, warm-up, steady state, and a rail that lags by a second.
    PFWindow w;
    const double one[]={5},close[]={5,5.05},warm[]={5,5.38};
    assert(!alignWindow(one,1,&w)&&!alignWindow(close,2,&w));
    assert(alignWindow(warm,2,&w)&&w.from==0&&w.to==1);CLOSE(w.railsFrom,5);
    double at[24],rail[24],zigzag=0;
    for(int phase=0;phase<14;phase++){
        const size_t n=13; // six seconds of half-second readings
        for(size_t i=0;i<n;i++)at[i]=100+(phase+(double)i)*.5;
        assert(alignWindow(at,n,&w)&&w.from==0&&w.to==10);CLOSE(w.railsFrom,at[2]);
        // Load alternates 10/20 W every 2 s with a fixed 5 W of unmetered power.
        double chip=0,used=0;
        #define LOAD(t) (fmod((t),4)<2?10.0:20.0)
        for(size_t i=1;i<=w.to;i++)chip+=LOAD(at[i]-.25)*.5;
        for(size_t i=0;i<n;i++)rail[i]=LOAD(at[i]-.25-PF_RAIL_DELAY)+5;
        used=chip/(at[w.to]-at[w.from]);
        CLOSE(meanSince(at,rail,n,w.railsFrom)-used,5);
        zigzag=fmax(zigzag,fabs(rail[n-1]-used-5));
        #undef LOAD
    }
    assert(zigzag>3); // the old point-in-time subtraction did swing
    const double t3[]={1,2,3},gap[]={4,NAN,8},gone[]={4,6,NAN};
    CLOSE(meanSince(t3,gap,3,0),8);assert(isnan(meanSince(t3,gone,3,0)));
    CLOSE(meanSince(t3,gap,3,9),8);CLOSE(meanSince(t3,gap,1,0),4);assert(isnan(meanSince(t3,gap,0,0)));
    puts("TelemetryMath: aligned power windows, signed data, units, charge, discharge, hybrid, unplug, missing, desktop OK");
}
