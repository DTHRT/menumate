import assert from "node:assert/strict";
import { offlineReply } from "./offline.ts";
import { reconcileOnboarding } from "./onboarding.ts";

const cases = [
  ["English", ["I like fish", "Shellfish and peanut allergies, vegetarian", "Mild"], ["Peanuts", "Shellfish"]],
  ["Russian", ["Люблю рыбу", "Аллергия на ракообразных, моллюсков и арахис. Вегетарианец", "Лёгкая острота"], ["Peanuts", "Shellfish"]],
  ["Korean", ["생선 좋아해요", "갑각류·조개류, 새우, 땅콩, 우유 알레르기. 채식주의", "순한맛"], ["Peanuts", "Shellfish", "Dairy"]],
] as const;

for (const [lang, answers, allergies] of cases) {
  Deno.test(`${lang}: offline parsing and union with model allergies`, () => {
    const result = offlineReply("onboard", answers.map((content) => ({ role: "user", content })), {}, null, lang);
    assert.deepEqual(result.profile_update?.allergies, [...allergies]);
    assert.equal(result.profile_update?.diet, "Vegetarian");
    assert.equal(result.reply, "");
    const merged = reconcileOnboarding([...answers], { allergies: ["eggs", "Shellfish"], diet: "none" });
    assert.deepEqual(new Set(merged?.allergies), new Set([...allergies, "Eggs"]));
    assert.equal(merged?.diet, "Vegetarian");
  });
}

Deno.test("ambiguous seafood covers fish and shellfish", () => {
  for (const answer of ["seafood", "морепродукты", "해산물"]) {
    assert.deepEqual(reconcileOnboarding(["Noodles", answer, "Mild"], { allergies: [] })?.allergies, ["Shellfish", "Fish"]);
  }
});

Deno.test("unparsed or unknown allergy answers are not confirmed", () => {
  for (const [lang, answer] of [
    ["English", "I have allergies"],
    ["Russian", "У меня аллергия"],
    ["Korean", "알레르기가 있어요"],
    ["Korean", "모르겠어요"],
  ]) {
    const messages = ["Noodles", answer, "Mild"].map((content) => ({ role: "user", content }));
    const result = offlineReply("onboard", messages, {}, null, lang);
    assert.equal(result.profile_update, null);
    assert.equal(result.reply, "");
  }
  assert.equal(reconcileOnboarding(["Noodles", "Shellfish", "Mild"], null), null);
  assert.equal(reconcileOnboarding(["Noodles", "Shellfish", "Mild"], {}), null);
  assert.equal(reconcileOnboarding(["Noodles", "", "Mild"], { allergies: [] }), null);
  assert.equal(reconcileOnboarding(["Noodles", "Vegetarian, halal", "Mild"], { allergies: [] }), null);
});

Deno.test("localized spice choices are preserved", () => {
  assert.equal(reconcileOnboarding(["면", "알레르기 없음", "아주 매운맛 🔥"], { allergies: [] })?.spice, 3);
});

Deno.test("explicitly no allergies is valid and food likes are not allergens", () => {
  for (const answer of ["No allergies", "Без аллергий", "알레르기 없음"]) {
    assert.deepEqual(reconcileOnboarding(["Love seafood", answer, "Mild"], { allergies: [] })?.allergies, []);
  }
});
