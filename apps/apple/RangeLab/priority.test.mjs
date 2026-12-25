import test from 'node:test';
import assert from 'node:assert/strict';
import {shouldYield,desiredLanes} from './priority.mjs';

const slow = {received: 122880, remaining: 2097152, elapsedMs: 6200, rotations: 3};
const near = {distance: 0, ahead: 8, sinceLast: 900};

test('the oldest gap can be rescued after three slow sessions', () => {
  assert(shouldYield(slow,near));
  assert(!shouldYield(slow,{...near,distance:3}));
  assert(!shouldYield(slow,{...near,ahead:80}));
});
test('avoid churn on fast or nearly finished requests', () => {
  assert(!shouldYield({...slow,received:2000000},near));
  assert(!shouldYield({...slow,remaining:32000},near));
  assert(!shouldYield(slow,{...near,sinceLast:100}));
  assert(!shouldYield({...slow,elapsedMs:3600},near));
});
test('grow when low, keep a stable band and cool down above it', () => {
  assert.deepEqual([1,2,4,8].map(n=>desiredLanes(n,10)),[2,4,8,8]);
  assert.equal(desiredLanes(4,145),4);
  assert.equal(desiredLanes(4,170),3);
  assert.equal(desiredLanes(1,170),1);
});
