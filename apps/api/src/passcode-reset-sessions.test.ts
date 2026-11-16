import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { mkdtemp, rm } from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import test from "node:test";
import { runInNewContext } from "node:vm";
import ts from "typescript";

import { createSessionStore, type SessionSubject } from "./session-store.js";

const source = readFileSync(new URL("./server.ts", import.meta.url), "utf8");
const parsed = ts.createSourceFile("server.ts", source, ts.ScriptTarget.Latest, true);
const functions = ["handleResetMemberPasscode", "memberIdentityFromCode", "sessionSubject"];
const handlerSource = functions.map((name) => {
  const declaration = parsed.statements.find((node) => ts.isFunctionDeclaration(node) && node.name?.text === name);
  assert.ok(declaration, `Missing server handler dependency: ${name}`);
  return declaration.getText(parsed);
}).join("\n");
const executable = ts.transpile(handlerSource, { target: ts.ScriptTarget.ES2022 });

const member = { role: "member" as const, memberId: "member-reset", memberName: "Family" };
const code = { id: member.memberId, name: member.memberName, credits: { remaining: 100 } };

test("resetting a passcode revokes every existing session before issuing the replacement", async (t) => {
  const dir = await mkdtemp(path.join(os.tmpdir(), "wwp-passcode-reset-"));
  t.after(() => rm(dir, { recursive: true, force: true }));
  const sessions = createSessionStore({ backend: "local", localDataDir: dir });
  const oldDevice = await sessions.create(member);
  const secondDevice = await sessions.create(member);
  const otherMember = await sessions.create({ ...member, memberId: "other-member" });
  let replacementCookie: string | undefined;

  const handleReset = runInNewContext(`${executable}; handleResetMemberPasscode`, {
    Date,
    readBody: async () => ({ inviteCode: "reset-invitation", newPasscode: "changed-passcode" }),
    invitationCodeFromInput: (value: string) => value,
    passcodeValidationError: () => undefined,
    accessStore: { resetMemberPasscode: async () => ({ ok: true, code }), findMemberByCode: async () => member },
    sessionStore: sessions,
    recordLoginAudit: async () => undefined,
    logInfo() {},
    durationMs: () => 0,
    sendAuthenticatedSession: async (_request: unknown, _response: unknown, status: number, subject: SessionSubject) => {
      assert.equal(status, 200);
      assert.equal(await sessions.authenticate(oldDevice.cookieValue), undefined, "first device remains signed in after reset");
      assert.equal(await sessions.authenticate(secondDevice.cookieValue), undefined, "second device remains signed in after reset");
      replacementCookie = (await sessions.create(subject)).cookieValue;
    }
  });

  await handleReset({}, {}, { requestId: "isolated-reset-test" });
  assert.ok(replacementCookie);
  assert.equal((await sessions.authenticate(replacementCookie))?.subject.role, "member");
  assert.ok(await sessions.authenticate(otherMember.cookieValue), "another member's session must remain valid");
});

test("a rejected reset invitation preserves the member's current sessions", async (t) => {
  const dir = await mkdtemp(path.join(os.tmpdir(), "wwp-passcode-reset-"));
  t.after(() => rm(dir, { recursive: true, force: true }));
  const sessions = createSessionStore({ backend: "local", localDataDir: dir });
  const current = await sessions.create(member);
  let failure: string | undefined;
  const handleReset = runInNewContext(`${executable}; handleResetMemberPasscode`, {
    Date,
    readBody: async () => ({ inviteCode: "invalid", newPasscode: "changed-passcode" }),
    invitationCodeFromInput: (value: string) => value,
    passcodeValidationError: () => undefined,
    accessStore: { resetMemberPasscode: async () => ({ ok: false, reason: "invalid_invite" }) },
    sessionStore: sessions,
    logWarn() {},
    durationMs: () => 0,
    sendInvitationClaimError: (reason: string) => { failure = reason; },
    sendAuthenticatedSession: async () => assert.fail("an invalid reset must not create a session")
  });

  await handleReset({}, {}, { requestId: "isolated-invalid-reset-test" });
  assert.equal(failure, "invalid_invite");
  assert.ok(await sessions.authenticate(current.cookieValue));
});

test("a session revocation failure prevents issuing a successful reset session", async () => {
  const failure = new Error("session storage unavailable");
  const handleReset = runInNewContext(`${executable}; handleResetMemberPasscode`, {
    Date,
    readBody: async () => ({ inviteCode: "reset-invitation", newPasscode: "changed-passcode" }),
    invitationCodeFromInput: (value: string) => value,
    passcodeValidationError: () => undefined,
    accessStore: { resetMemberPasscode: async () => ({ ok: true, code }), findMemberByCode: async () => member },
    sessionStore: { revokeSubject: async () => { throw failure; } },
    recordLoginAudit: async () => undefined,
    logInfo() {},
    durationMs: () => 0,
    sendAuthenticatedSession: async () => assert.fail("revocation failure must not issue a new session")
  });

  await assert.rejects(handleReset({}, {}, { requestId: "isolated-reset-storage-failure" }), (error: unknown) => error === failure);
});
