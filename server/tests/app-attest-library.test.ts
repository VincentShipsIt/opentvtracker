import { describe, expect, test } from "bun:test";
import { NodeAppAttestCryptography } from "../src/security";
import fixtures from "./fixtures/app-attest.json";

// Genuine device output, so a library or runtime upgrade that breaks App Attest
// fails here. The other suites replace this cryptography with a mock.
const cryptography = new NodeAppAttestCryptography();
const app = {
  bundleID: "io.uebelacker.AppAttestExample",
  teamID: "V8H6LQ9448",
};

function attestationInput(fixture: {
  attestation: string;
  challenge: string;
  keyId: string;
}) {
  return {
    ...app,
    attestation: Uint8Array.from(Buffer.from(fixture.attestation, "base64")),
    challenge: Buffer.from(fixture.challenge, "base64").toString("utf8"),
    keyID: fixture.keyId,
    allowDevelopmentEnvironment: false,
  };
}

const assertionInput = {
  ...app,
  assertion: Uint8Array.from(
    Buffer.from(
      "omlzaWduYXR1cmVYRzBFAiBB8BGAwkmFCg1M5J0mOYEun0SUN1/lse79/7ypG9WiMQIhAIHvqj7eg59B1PMFX1CN4GMGlsgfFtdL30pHCf7G/dNRcWF1dGhlbnRpY2F0b3JEYXRhWCXKPdw7T3iujcFZbHVrHX0mDSMrNms5PzEbrFbQPRA6rEAAAAAB",
      "base64",
    ),
  ),
  payload:
    '{"subject":"Lorem ipsum","message":"Lorem ipsum dolor sit amet, consectetur adipiscing elit."}',
  publicKey:
    "-----BEGIN PUBLIC KEY-----\nMFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEg69t2YzgcPTLUx8Zgu+rbcikeaEL\n8Ppb+HG0QTIulz8YUB9tgv1pDRruWk87nZC3our56pzIWaqXEbaWyamdzA==\n-----END PUBLIC KEY-----\n",
  signCount: 0,
};

describe("App Attest library", () => {
  test("accepts a genuine production attestation", () => {
    const result = cryptography.verifyAttestation(
      attestationInput(fixtures.production),
    );
    expect(result.environment).toBe("production");
    expect(result.publicKey).toContain("BEGIN PUBLIC KEY");
    expect(result.receipt.byteLength).toBeGreaterThan(0);
  });

  test("accepts a development attestation only when allowed", () => {
    const input = attestationInput(fixtures.development);
    expect(() => cryptography.verifyAttestation(input)).toThrow();
    expect(
      cryptography.verifyAttestation({
        ...input,
        allowDevelopmentEnvironment: true,
      }).environment,
    ).toBe("development");
  });

  test("rejects an attestation for another challenge or team", () => {
    const input = attestationInput(fixtures.production);
    expect(() =>
      cryptography.verifyAttestation({ ...input, challenge: "replayed" }),
    ).toThrow();
    expect(() =>
      cryptography.verifyAttestation({ ...input, teamID: "ABCDE12345" }),
    ).toThrow();
  });

  test("accepts a genuine assertion and returns its counter", () => {
    expect(cryptography.verifyAssertion(assertionInput)).toEqual({
      signCount: 1,
    });
  });

  test("rejects a tampered or replayed assertion", () => {
    expect(() =>
      cryptography.verifyAssertion({ ...assertionInput, payload: "{}" }),
    ).toThrow();
    expect(() =>
      cryptography.verifyAssertion({ ...assertionInput, signCount: 1 }),
    ).toThrow();
  });
});
