#!/usr/bin/env node
/**
 * Generate Web Push VAPID keys using Node crypto only (no npm deps).
 * Prints a single JSON line: {"publicKey":"...","privateKey":"..."}.
 * Callers must not log the output.
 */
'use strict';

const crypto = require('crypto');

function b64url(buf) {
  return Buffer.from(buf)
    .toString('base64')
    .replace(/\+/g, '-')
    .replace(/\//g, '_')
    .replace(/=+$/g, '');
}

const { privateKey, publicKey } = crypto.generateKeyPairSync('ec', {
  namedCurve: 'P-256',
});

const pubJwk = publicKey.export({ format: 'jwk' });
const privJwk = privateKey.export({ format: 'jwk' });

const x = Buffer.from(pubJwk.x, 'base64url');
const y = Buffer.from(pubJwk.y, 'base64url');
const pub = Buffer.concat([Buffer.from([0x04]), x, y]);
const priv = Buffer.from(privJwk.d, 'base64url');

process.stdout.write(
  JSON.stringify({
    publicKey: b64url(pub),
    privateKey: b64url(priv),
  }),
);
