"use strict";
const fs = require("node:fs");
const path = require("node:path");
const vscode = require("vscode");
const { LanguageClient, TransportKind } = require("vscode-languageclient/node");

let client;

function serverFolder(extension) {
  const packed = path.join(extension, "server.json");
  return fs.existsSync(packed) ? JSON.parse(fs.readFileSync(packed, "utf8")).folder : path.join(extension, "..", "lsp");
}

async function start(context) {
  const settings = vscode.workspace.getConfiguration("rux");
  const folder = serverFolder(context.extensionPath);
  const env = { ...process.env };
  if (settings.get("home")) env.RUX_HOME = settings.get("home");
  if (settings.get("timeout")) env.RUX_LSP_TIMEOUT = String(settings.get("timeout"));
  const server = {
    command: settings.get("python"),
    args: [path.join(folder, "rux_lsp.py")],
    options: { cwd: folder, env },
    transport: TransportKind.stdio,
  };
  client = new LanguageClient("rux", "Rux", server, {
    documentSelector: [{ scheme: "file", language: "rux" }, { scheme: "file", language: "rul" }],
    initializationOptions: { libraries: settings.get("libraries") },
  });
  try {
    await client.start();
  } catch (error) {
    vscode.window.showErrorMessage(`The Rux language server does not start: ${error.message}`);
  }
}

exports.activate = async function (context) {
  if (vscode.workspace.isTrusted) await start(context);
  else context.subscriptions.push(vscode.workspace.onDidGrantWorkspaceTrust(() => start(context)));
};

exports.deactivate = () => client?.stop();
