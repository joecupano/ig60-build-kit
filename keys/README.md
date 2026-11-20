# keys/: your own signing and device keys

The kit uses the files here in place of Ezurio's development keys, which ship
in Ezurio's public source (`som-external/board/configs-common/keys/`) and so
protect nothing. Everything in this folder except this README is ignored by
Git. Never commit private keys.

| File | Used for |
|---|---|
| `update_signing.key` | Private key that signs `ig60ll.swu` (`sw-description.sig`). Not needed if `IG60_SIGN_CMD` in `kit.conf` signs with a KMS or HSM. |
| `update_signing.crt` | Its certificate. Built into the image's `/rodata` as the key gateways trust for updates, and used by `ig60 verify-swu`. |
| `rest-server/server.crt`, `server.key`, `ca.crt` | REST server certificate, key and CA chain placed in `/rodata`. All three or none. |

`ig60 keys-init` creates a set for lab use. For production, generate the keys
on a secured machine or in an HSM, keep offline backups of the private keys,
and give the build host only what it needs. **If you lose the update-signing
private key, gateways that trust its certificate can never be updated again.**

Not replaced by the kit: `key-fs.bin`, the key that encrypts `/rodata`.
Ezurio's build writes it in two places that must match: into `/rodata`, and
into U-Boot's device tree (`/encryption`, property `summit,fs-key`), from
where the gateway loads it into the kernel key ring at boot. That happens in
Ezurio's production flow (`KEYS_DIR` with `encrypted_filesystem_key.bin`),
which goes with secure-boot provisioning: Microchip SAMA5D3 licence files, a
customer secure-boot encryption key and the Secure SAM-BA Cipher tool. Without
an encrypted boot chain the key sits in plain text inside `u-boot.itb`, so a
custom key on its own adds little. Agree production key provisioning,
including who programs the processor's key, with Ezurio.
