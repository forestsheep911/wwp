import assert from "node:assert/strict";
import test from "node:test";
import {
  canAccessExtrasSection,
  VIP_TYPES,
  canAccessResult,
  canBrowseResult,
  contentScopeDisplayLabel,
  EXTRAS_ACCESS_SCOPE,
  isExtrasResult,
  normalizeAccessScope,
  normalizeAccessScopes,
  requiredAccessScopesForResult
} from "./content-access.js";

test("normalizeAccessScope maps known aliases and ignores public markers", () => {
  assert.equal(normalizeAccessScope("BL"), "bl");
  assert.equal(normalizeAccessScope("  bl "), "bl");
  assert.equal(normalizeAccessScope("成人向"), "adult");
  assert.equal(normalizeAccessScope("周边入口"), EXTRAS_ACCESS_SCOPE);
  assert.equal(normalizeAccessScope("全员"), "");
  assert.equal(normalizeAccessScope("public"), "");
  assert.equal(normalizeAccessScope("妈妈专享"), "妈妈专享");
  assert.deepEqual(normalizeAccessScopes(["BL", "bl", "全员", " 成人向 ", "妈妈专享"]), ["bl", "adult", "妈妈专享"]);
  assert.equal(contentScopeDisplayLabel("bl"), "BL");
  assert.equal(contentScopeDisplayLabel("extras"), "短剧入口");
  assert.equal(contentScopeDisplayLabel("妈妈专享"), "妈妈专享");
});

test("canAccessResult enforces extras section gate and per-group restrictions", () => {
  const normalMovie = { metadata: { catalogSection: "library" as const } };
  const adultMovie = { metadata: { catalogSection: "library" as const, accessGroups: ["成人向"] } };
  const generalShort = { metadata: { catalogSection: "extras" as const } };
  const blShort = { metadata: { catalogSection: "extras" as const, accessGroups: ["BL"] } };

  const admin = { role: "admin" as const };
  const child = { role: "member" as const, contentScopes: [] };
  const extrasOnly = { role: "member" as const, contentScopes: ["extras"] };
  const extrasWithBl = { role: "member" as const, contentScopes: ["extras", "BL"] };
  const blWithoutExtras = { role: "member" as const, contentScopes: ["BL"] };

  assert.equal(isExtrasResult(generalShort), true);
  assert.equal(isExtrasResult(normalMovie), false);
  assert.deepEqual(requiredAccessScopesForResult(blShort), ["extras", "bl"]);

  // Admin accesses everything.
  assert.equal(canAccessExtrasSection(admin), true);
  assert.equal(canAccessResult(normalMovie, admin), true);
  assert.equal(canAccessResult(adultMovie, admin), true);
  assert.equal(canAccessResult(generalShort, admin), true);
  assert.equal(canAccessResult(blShort, admin), true);

  // Child sees only unrestricted movies.
  assert.equal(canAccessExtrasSection(child), false);
  assert.equal(canAccessResult(normalMovie, child), true);
  assert.equal(canAccessResult(adultMovie, child), false);
  assert.equal(canAccessResult(generalShort, child), false);
  assert.equal(canAccessResult(blShort, child), false);

  // Member with extras gate sees general shorts, not BL shorts.
  assert.equal(canAccessExtrasSection(extrasOnly), true);
  assert.equal(canAccessResult(generalShort, extrasOnly), true);
  assert.equal(canAccessResult(blShort, extrasOnly), false);

  // Member with extras + BL sees both general and BL shorts, still not adult movie.
  assert.equal(canAccessResult(generalShort, extrasWithBl), true);
  assert.equal(canAccessResult(blShort, extrasWithBl), true);
  assert.equal(canAccessResult(adultMovie, extrasWithBl), false);

  // Having BL without extras gate still blocks Extras DB entries.
  assert.equal(canAccessExtrasSection(blWithoutExtras), false);
  assert.equal(canAccessResult(blShort, blWithoutExtras), false);
});

test("ordinary films and shorts share playback, sensitive catalogs are private and adult overrides BL", () => {
  const results = [
    { metadata: { catalogSection: "library" } },
    { metadata: { catalogSection: "extras" } },
    { metadata: { catalogSection: "extras", accessGroups: ["bl"] } },
    { metadata: { catalogSection: "extras", accessGroups: ["adult"] } },
    { metadata: { catalogSection: "extras", accessGroups: ["BL", "成人向"] } },
    { metadata: { catalogSection: "extras", accessGroups: ["BL成人"] } }
  ] as const;
  for (let mask = 0; mask < 8; mask++) {
    const active = VIP_TYPES.filter((_, index) => mask & (1 << index));
    const identity = { vipTypes: active.map(plan => plan.id), contentScopes: ["extras", ...active.flatMap(plan => [...plan.scopes])] };
    results.forEach((result, index) => {
      const right = [1, 1, 2, 4, 4, 4][index];
      assert.equal(canAccessResult(result, identity), Boolean(mask & right));
      assert.equal(canBrowseResult(result, identity), right === 1 || Boolean(mask & right));
    });
    assert.equal(canAccessResult({ metadata: { accessGroups: ["bl", "adult", "family"] } }, identity), false);
  }
});
