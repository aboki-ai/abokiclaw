// Whatsapp plugin module implements login behavior.
import { formatCliCommand } from "openclaw/plugin-sdk/cli-runtime";
import { logInfo } from "openclaw/plugin-sdk/logging-core";
import { getRuntimeConfig } from "openclaw/plugin-sdk/runtime-config-snapshot";
import { danger, success } from "openclaw/plugin-sdk/runtime-env";
import { defaultRuntime, type RuntimeEnv } from "openclaw/plugin-sdk/runtime-env";
import { resolveWhatsAppAccount } from "./accounts.js";
import { restoreCredsFromBackupIfNeeded } from "./auth-store.js";
import { closeWaSocketSoon, waitForWhatsAppLoginResult } from "./connection-controller.js";
import { renderQrTerminal } from "./qr-terminal.js";
import { createWaSocket, waitForWaConnection } from "./session.js";
import { resolveWhatsAppSocketTiming } from "./socket-timing.js";

export async function loginWeb(
  verbose: boolean,
  waitForConnection?: typeof waitForWaConnection,
  runtime: RuntimeEnv = defaultRuntime,
  accountId?: string,
  // Fork (abokiclaw): when set, link via WhatsApp's 8-char pairing code
  // instead of QR. Digits only; "+", spaces, and dashes are stripped.
  phoneNumber?: string,
) {
  const cfg = getRuntimeConfig();
  const account = resolveWhatsAppAccount({ cfg, accountId });
  const socketTiming = resolveWhatsAppSocketTiming(cfg);
  const restoredFromBackup = await restoreCredsFromBackupIfNeeded(account.authDir);
  const usePairingCode = typeof phoneNumber === "string" && phoneNumber.trim().length > 0;
  const sanitizedPhone = usePairingCode ? phoneNumber!.replace(/[^0-9]/g, "") : "";
  if (usePairingCode && sanitizedPhone.length < 8) {
    throw new Error(
      `--phone-number must be an E.164 phone number with at least 8 digits; got "${phoneNumber}"`,
    );
  }
  const onQr = usePairingCode
    ? () => {
        // pairing-code flow: suppress QR rendering entirely.
      }
    : (qr: string) => {
        runtime.log("Open the WhatsApp app, go to Linked Devices, then scan this QR:");
        void renderQrTerminal(qr, { small: true })
          .then((output) => {
            runtime.log(output.endsWith("\n") ? output.slice(0, -1) : output);
          })
          .catch((err: unknown) => {
            runtime.error(`failed rendering WhatsApp QR: ${String(err)}`);
          });
      };
  let sock = await createWaSocket(false, verbose, {
    authDir: account.authDir,
    ...socketTiming,
    onQr,
  });
  if (usePairingCode) {
    // requestPairingCode only works on a fresh (unregistered) session.
    const isRegistered = Boolean(
      (sock as unknown as { authState?: { creds?: { registered?: boolean } } }).authState?.creds
        ?.registered,
    );
    if (isRegistered) {
      runtime.log(
        success(
          "WhatsApp session already linked; no pairing code needed. Re-running connection check…",
        ),
      );
    } else {
      // Baileys needs a moment to complete the noise handshake before the
      // server will issue a pairing code.
      await new Promise((resolve) => setTimeout(resolve, 3000));
      try {
        const code = await sock.requestPairingCode(sanitizedPhone);
        const pretty = code.length === 8 ? `${code.slice(0, 4)}-${code.slice(4)}` : code;
        runtime.log(
          [
            "",
            success(`📱 WhatsApp pairing code:  ${pretty}`),
            "",
            `On the phone for +${sanitizedPhone}:`,
            "  1. Open WhatsApp → Settings (or ⋮) → Linked Devices",
            "  2. Tap 'Link a Device'",
            "  3. Tap 'Link with phone number instead'",
            `  4. Enter the code above:  ${pretty}`,
            "",
            "Waiting for confirmation…",
            "",
          ].join("\n"),
        );
      } catch (err) {
        runtime.error(
          danger(
            `Could not request a WhatsApp pairing code: ${String(err)}. Retry without --phone-number to fall back to the QR flow.`,
          ),
        );
        throw err;
      }
    }
  }
  logInfo("Waiting for WhatsApp connection...", runtime);
  try {
    const result = await waitForWhatsAppLoginResult({
      sock,
      authDir: account.authDir,
      isLegacyAuthDir: account.isLegacyAuthDir,
      verbose,
      runtime,
      waitForConnection,
      socketTiming,
      onQr,
      onSocketReplaced: (replacementSock) => {
        sock = replacementSock;
      },
    });
    if (result.outcome === "connected") {
      runtime.log(
        success(
          result.restarted
            ? "✅ Linked after restart; web session ready."
            : restoredFromBackup
              ? "✅ Recovered from creds.json.bak; web session ready."
              : "✅ Linked! Credentials saved for future sends.",
        ),
      );
      return;
    }

    if (result.outcome === "logged-out") {
      runtime.error(
        danger(
          `WhatsApp reported the session is logged out. Cleared cached web session; please rerun ${formatCliCommand("openclaw channels login")} and scan the QR again.`,
        ),
      );
      throw new Error("Session logged out; cache cleared. Re-run login.", {
        cause: result.error,
      });
    }

    runtime.error(danger(`WhatsApp Web connection ended before fully opening. ${result.message}`));
    throw new Error(result.message, { cause: result.error });
  } finally {
    // Let Baileys flush any final events before closing the socket.
    closeWaSocketSoon(sock);
  }
}
