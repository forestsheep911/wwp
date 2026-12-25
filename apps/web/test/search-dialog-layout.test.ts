import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

const source = readFileSync(
  new URL("../src/cinema/components/SearchDialog.tsx", import.meta.url),
  "utf8"
);

test("desktop search dialog keeps one stable viewport before and after results load", () => {
  assert.match(source, /sm:h-\[min\(86vh,780px\)\]/);
  assert.match(source, /grid-rows-\[auto_auto_auto_minmax\(0,1fr\)\]/);
  assert.match(source, /sm:\[scrollbar-gutter:stable\]/);
});

test("search and loading icons share a fixed-size slot in the submit button", () => {
  assert.match(source, /SubmitIcon = loading \? Loader2 : Search/);
  assert.match(source, /<SubmitIcon className=\{`h-4 w-4 shrink-0/);
});

test("desktop search keeps results in the dialog instead of offering a legacy list transition", () => {
  assert.doesNotMatch(source, /copy\.search\.viewAll/);
});
