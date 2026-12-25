import assert from 'node:assert/strict';
import { FramePace } from './web/framePace';

/** Runs [seconds] of a page whose frames take [cost] milliseconds at each number of frames apart. */
function run(pace: FramePace, seconds: number, cost: (apart: number) => number, from = 0) {
    let now = from;
    const seen = new Map<number, number>();
    while (now < from + seconds * 1000) {
        now += cost(pace.framesApart());
        pace.frame(now);
        seen.set(pace.framesApart(), (seen.get(pace.framesApart()) ?? 0) + 1);
    }
    return { now, seen };
}

{
    const pace = new FramePace();
    const { seen } = run(pace, 10, () => 16.7);
    assert.deepEqual([...seen.keys()], [1], 'a page on time draws its moving cards every frame');
}
{
    const pace = new FramePace();
    const { seen } = run(pace, 60, (apart) => 10 + 50 / apart);
    assert(seen.get(4)! > 5 * (seen.get(3) ?? 0), 'a late page draws them as seldom as every fourth frame');
}
{
    const pace = new FramePace();
    const { seen } = run(pace, 60, () => 33.3);
    assert.equal(pace.framesApart(), 1, 'a 30 Hz screen is not a late page');
    assert(!seen.has(3) && (seen.get(2) ?? 0) <= 20, 'it is tried once and left alone');
}
{
    const pace = new FramePace();
    const { now } = run(pace, 20, (apart) => 10 + 50 / apart);
    run(pace, 30, () => 16.7, now);
    assert.equal(pace.framesApart(), 1, 'every frame again once the page keeps up');
}
{
    const pace = new FramePace();
    const { now } = run(pace, 20, (apart) => 33.3 + 50 / apart);
    assert(pace.framesApart() > 1);
    run(pace, 60, () => 33.3, now);
    assert.equal(pace.framesApart(), 1, 'on a 30 Hz screen too');
}
{
    const pace = new FramePace();
    let now = 0;
    for (let i = 0; i < 100; i++) pace.frame(now += 5000);
    assert.equal(pace.framesApart(), 1, 'a hidden page is not a late one');
}
console.log('moving cards are drawn less often only while that helps the page');
