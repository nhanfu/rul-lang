const assert = require("node:assert");
const { readFileSync, writeFileSync } = require("node:fs");
const path = require("node:path");
const vscode = require("vscode");

async function until(what, wanted) {
  for (let i = 0; i < 150; i++) {
    const value = wanted();
    if (value) return value;
    await new Promise((resolve) => setTimeout(resolve, 100));
  }
  throw new Error(`no ${what} within 15 s`);
}

exports.run = async function () {
  const lines = [];
  const step = async (name, body) => {
    try {
      await body();
      lines.push(`PASS ${name}`);
    } catch (error) {
      lines.push(`FAIL ${name}: ${error.message}`);
    }
  };
  const folder = process.env.RUX_EDITOR_WORK;
  const file = vscode.Uri.file(path.join(folder, "bad_and_index.rux"));
  let document;
  await step("a .rux file has the language rux, a .rul file has rul", async () => {
    document = await vscode.workspace.openTextDocument(file);
    await vscode.window.showTextDocument(document);
    const rul = await vscode.workspace.openTextDocument(vscode.Uri.file(path.join(folder, "a.rul")));
    assert.deepStrictEqual([document.languageId, rul.languageId], ["rux", "rul"]);
  });
  await step("the extension starts its server", async () => {
    await vscode.extensions.getExtension("local.rux").activate();
  });
  await step("an edit and a save show the error of ruxc under the right word", async () => {
    const edit = new vscode.WorkspaceEdit();
    edit.insert(file, document.lineAt(document.lineCount - 1).range.end, "\n");
    await vscode.workspace.applyEdit(edit);
    assert(await document.save());
    const [error] = await until("error", () => {
      const found = vscode.languages.getDiagnostics(file);
      return found.length && found;
    });
    assert.strictEqual(error.range.start.line, 8);
    assert.strictEqual(document.getText(error.range), "i");
    assert.match(error.message, /help: add a guard/);
    assert.strictEqual(error.severity, vscode.DiagnosticSeverity.Error);
  });
  await step("the corrected file has no error", async () => {
    const edit = new vscode.WorkspaceEdit();
    const whole = new vscode.Range(0, 0, document.lineCount, 0);
    edit.replace(file, whole, "entry fn main() -> i64 {\n  return 0\n}\n");
    await vscode.workspace.applyEdit(edit);
    assert(await document.save());
    await until("empty list", () => vscode.languages.getDiagnostics(file).length === 0);
  });
  await step("a project cannot choose the compiler or the interpreter", async () => {
    const { properties } = JSON.parse(readFileSync(path.join(process.env.RUX_EXTENSION, "package.json"))).contributes.configuration;
    assert(Object.keys(properties).length >= 3);
    for (const [name, setting] of Object.entries(properties)) assert.strictEqual(setting.scope, "machine", name);
    const now = vscode.workspace.getConfiguration("rux", file).get("python");
    assert.strictEqual(now, "python3");
  });
  writeFileSync(path.join(folder, "result"), lines.join("\n") + "\n");
};
