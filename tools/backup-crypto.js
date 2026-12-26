'use strict';

// Streaming AES-256-GCM encryption for recovery archives.
// The passphrase is read from stdin so it is not placed in process arguments.
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const { promisify } = require('node:util');
const { pipeline } = require('node:stream/promises');
const { Writable } = require('node:stream');

const MAGIC = Buffer.from('BMENC001', 'ascii'); // 8 bytes
const HEADER_LENGTH = 8 + 16 + 12;
const TAG_LENGTH = 16;
const scrypt = promisify(crypto.scrypt);

async function readPassphrase() {
  const chunks = [];
  for await (const chunk of process.stdin) {
    chunks.push(Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk));
  }
  let password = Buffer.concat(chunks);
  while (password.length && (password[password.length - 1] === 10 || password[password.length - 1] === 13)) {
    password.subarray(password.length - 1).fill(0);
    password = password.subarray(0, password.length - 1);
  }
  if (password.length < 16) {
    password.fill(0);
    throw new Error('Use a passphrase containing at least 16 UTF-8 bytes.');
  }
  return password;
}

async function deriveKey(passphrase, salt) {
  return scrypt(passphrase, salt, 32, {
    N: 1 << 15,
    r: 8,
    p: 1,
    maxmem: 64 * 1024 * 1024
  });
}

async function encryptFile(inputPath, outputPath, passphrase) {
  const salt = crypto.randomBytes(16);
  const iv = crypto.randomBytes(12);
  const key = await deriveKey(passphrase, salt);
  const cipher = crypto.createCipheriv('aes-256-gcm', key, iv);
  const output = fs.createWriteStream(outputPath, { flags: 'wx' });
  output.write(Buffer.concat([MAGIC, salt, iv]));

  const sink = new Writable({
    write(chunk, encoding, callback) {
      if (output.write(chunk)) callback();
      else output.once('drain', callback);
    },
    final(callback) {
      try {
        output.end(cipher.getAuthTag(), callback);
      } catch (error) {
        callback(error);
      }
    }
  });

  try {
    await pipeline(fs.createReadStream(inputPath), cipher, sink);
  } catch (error) {
    output.destroy();
    try { fs.unlinkSync(outputPath); } catch {}
    throw error;
  } finally {
    key.fill(0);
  }
}

async function decryptFile(inputPath, outputPath, passphrase) {
  const stat = fs.statSync(inputPath);
  if (stat.size < HEADER_LENGTH + TAG_LENGTH) {
    throw new Error('Encrypted file is too small or damaged.');
  }

  const fd = fs.openSync(inputPath, 'r');
  const header = Buffer.alloc(HEADER_LENGTH);
  const tag = Buffer.alloc(TAG_LENGTH);
  try {
    if (fs.readSync(fd, header, 0, HEADER_LENGTH, 0) !== HEADER_LENGTH) {
      throw new Error('Cannot read encrypted file header.');
    }
    if (fs.readSync(fd, tag, 0, TAG_LENGTH, stat.size - TAG_LENGTH) !== TAG_LENGTH) {
      throw new Error('Cannot read encrypted file authentication tag.');
    }
  } finally {
    fs.closeSync(fd);
  }

  if (!header.subarray(0, MAGIC.length).equals(MAGIC)) {
    throw new Error('Unknown encrypted file format.');
  }

  const salt = header.subarray(8, 24);
  const iv = header.subarray(24, 36);
  const key = await deriveKey(passphrase, salt);
  const decipher = crypto.createDecipheriv('aes-256-gcm', key, iv);
  decipher.setAuthTag(tag);
  const output = fs.createWriteStream(outputPath, { flags: 'wx' });

  try {
    await pipeline(
      fs.createReadStream(inputPath, { start: HEADER_LENGTH, end: stat.size - TAG_LENGTH - 1 }),
      decipher,
      output
    );
  } catch (error) {
    output.destroy();
    try { fs.unlinkSync(outputPath); } catch {}
    throw new Error('Decryption/authentication failed. Check the passphrase and all archive parts.');
  } finally {
    key.fill(0);
    header.fill(0);
    tag.fill(0);
  }
}

async function main() {
  const [mode, input, output] = process.argv.slice(2);
  if (!['encrypt', 'decrypt'].includes(mode) || !input || !output) {
    throw new Error('Usage: node backup-crypto.js <encrypt|decrypt> <input-file> <output-file>');
  }
  const inputPath = path.resolve(input);
  const outputPath = path.resolve(output);
  if (!fs.statSync(inputPath).isFile()) throw new Error('Input path must be a file.');
  const passphrase = await readPassphrase();
  try {
    if (mode === 'encrypt') await encryptFile(inputPath, outputPath, passphrase);
    else await decryptFile(inputPath, outputPath, passphrase);
  } finally {
    passphrase.fill(0);
  }
  console.log(`${mode} completed: ${outputPath}`);
}

main().catch(error => {
  console.error(`Backup crypto error: ${error.message}`);
  process.exitCode = 1;
});
