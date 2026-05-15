# JSON Web Token (JWT) — RFC 7519 Summary
> **Source:** [https://www.rfc-editor.org/rfc/rfc7519.txt](https://www.rfc-editor.org/rfc/rfc7519.txt)
> **Audience:** Beginners with tokens

---

## Glossary

Start here. These terms appear throughout the spec — understanding them makes everything else click.

| Term | Plain English Explanation |
|------|---------------------------|
| **JWT (JSON Web Token)** | A small, self-contained package of information (called "claims") that can be passed between systems. Think of it like a digital ID card. Pronounced "jot". |
| **Claim** | A single piece of information inside the token — for example, "this user's name is Alice" or "this token expires at 5pm". Each claim is a key-value pair. |
| **Claim Name** | The key part of a claim — always a string (e.g. `"iss"`, `"exp"`). |
| **Claim Value** | The value part of a claim — can be any valid JSON value (string, number, boolean, etc.). |
| **JWT Claims Set** | The full collection of all the claims bundled together as a JSON object. |
| **JWS (JSON Web Signature)** | A way of signing a JWT so the recipient can verify it hasn't been tampered with. Most JWTs you encounter are JWS tokens. |
| **JWE (JSON Web Encryption)** | A way of *encrypting* a JWT so only the intended recipient can read it. |
| **JOSE Header** | The first part of a JWT. It describes *how* the token is protected (which algorithm was used to sign or encrypt it). |
| **Base64url Encoding** | A way of converting binary data into safe text characters so the JWT can travel inside URLs or HTTP headers without breaking. |
| **Nested JWT** | A JWT inside another JWT — used when you want to both sign *and* encrypt a token. |
| **Unsecured JWT** | A JWT with no signature or encryption — the claims are just encoded, not protected. Use with caution. |
| **Payload** | The middle part of a JWT — contains the Claims Set. |
| **Signature** | The third part of a signed JWT — a cryptographic stamp that proves the token is authentic and unaltered. |
| **MAC (Message Authentication Code)** | A type of cryptographic "seal" that proves the message came from someone who knows a shared secret key. |
| **NumericDate** | A timestamp format used in JWTs — the number of seconds since 1 January 1970 (Unix time). |
| **StringOrURI** | A value that is either a plain string, or if it contains a colon (`:`), it must be a valid URI. Used for issuer and audience values. |
| **Collision-Resistant Name** | A name designed to be globally unique, so two different systems won't accidentally use the same name for different things. Examples: domain names, UUIDs. |

---

## What is a JWT?

A JWT is a compact, URL-safe way of sending information between two parties. It is most commonly used for **authentication** (proving who you are) and **authorisation** (proving what you're allowed to do).

The key idea is that a JWT is *self-contained*: the token carries all the information the recipient needs to trust it, without having to look anything up in a database.

A JWT looks like three chunks of text separated by dots:

```
eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiJhbGljZSJ9.SflKxwRJSMeKKF2QT4fwpMeJf36POk6yJV_adQssw5c
[  HEADER (base64url) ].[  PAYLOAD (base64url) ].[  SIGNATURE (base64url)  ]
```

Each section is Base64url-encoded, which makes it safe to put in URLs or HTTP headers.

---

## The Three Parts of a JWT

### 1. Header (JOSE Header)
Describes the token type and the algorithm used to secure it. Example:

```json
{
  "typ": "JWT",
  "alg": "HS256"
}
```

- `typ` — declares this is a JWT
- `alg` — the algorithm used to sign it (here, HMAC with SHA-256)
- `cty` — used only in Nested JWTs to signal that another JWT is inside

### 2. Payload (JWT Claims Set)
Contains the actual information — the claims. Example:

```json
{
  "iss": "auth.example.com",
  "sub": "alice",
  "exp": 1700000000
}
```

### 3. Signature
A cryptographic value computed over the header + payload. Proves the token wasn't tampered with.

---

## Standard (Registered) Claims

These are the official, pre-defined claim names. They're kept short because JWTs are designed to be compact.

| Claim | Full Name | What It Means |
|-------|-----------|---------------|
| `iss` | Issuer | Who created and signed this token (e.g. your login server) |
| `sub` | Subject | Who this token is *about* (e.g. the logged-in user's ID) |
| `aud` | Audience | Who is *allowed to use* this token (e.g. your API server) |
| `exp` | Expiration Time | When the token stops being valid (after this time, reject it) |
| `nbf` | Not Before | The earliest time the token is valid (don't accept it before this) |
| `iat` | Issued At | When the token was created |
| `jti` | JWT ID | A unique ID for this specific token (can be used to prevent reuse) |

None of these are mandatory — applications choose which ones they need.

### Public and Private Claims
Beyond the registered claims, you can add your own:

- **Public claims** — custom claims registered with IANA, or using a URI as the name to avoid clashes (e.g. `"https://myapp.com/roles": "admin"`)
- **Private claims** — agreed between just the producer and consumer; no registration needed, but beware of name collisions

---

## Creating and Validating a JWT

### Creating a JWT (simplified)
1. Build your claims as a JSON object
2. Base64url-encode the header and payload
3. Compute the signature over `header.payload`
4. Join all three with dots: `header.payload.signature`

### Validating a JWT (simplified)
When a server receives a JWT:
1. Split by `.` to get the three parts
2. Verify the signature is valid for this header + payload
3. Check `exp` — reject if the token has expired
4. Check `nbf` — reject if the token isn't valid yet
5. Check `iss` — is this from a trusted issuer?
6. Check `aud` — is this token intended for us?

If any check fails, reject the token.

---

## Signed vs. Encrypted JWTs

| | JWS (Signed) | JWE (Encrypted) |
|---|---|---|
| **Purpose** | Anyone can read it, but can verify it's authentic | Only the intended recipient can read it |
| **Use case** | Login tokens, API authentication | Sensitive personal data in tokens |
| **Parts** | 3 (header.payload.signature) | 5 (more complex structure) |

Most JWTs you'll encounter in the real world are **signed JWTs (JWS)**. The payload is *encoded* (Base64url), not encrypted — anyone can decode and read it. The signature just proves it hasn't been tampered with.

> ⚠️ Don't put secrets inside a signed-only JWT! The payload is readable by anyone who intercepts the token.

---

## Nested JWTs

A Nested JWT is a JWT wrapped inside another JWT. This allows you to:
- First sign a token, then encrypt the signed version (so the content is private but also authenticated)
- The `cty: "JWT"` header field signals that the payload is itself another JWT

---

## Security Highlights

- **Never trust a JWT blindly** — always validate the signature and all relevant claims
- **Be careful with algorithm choices** — accepting `"alg": "none"` (unsecured JWTs) in a production system is dangerous
- **Signing vs. Encryption order** — if you both sign and encrypt, sign first, then encrypt
- **Short expiry times** — keep `exp` values short to limit the damage if a token is stolen
- **The `jti` claim** — can be used with a server-side blocklist to prevent token replay attacks

---

## Quick Analogy

Think of a JWT like a **signed cheque**:
- The **header** is the bank's stamp on the back saying how to verify it
- The **payload** is the information written on the cheque (amount, payee, date)
- The **signature** is the account holder's signature proving it's genuine

Anyone can *read* the cheque, but only the bank can verify the signature. Once the cheque expires (`exp`), it's no good even if the signature is valid.
