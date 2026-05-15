# OpenID Connect Core 1.0 — Summary
> **Source:** [https://openid.net/specs/openid-connect-core-1_0.html](https://openid.net/specs/openid-connect-core-1_0.html)
> **Audience:** Beginners building on OAuth 2.0 knowledge

> 💡 **JWT background needed?** Sections that require JWT knowledge are marked with a 🔑 symbol. Refer to the companion document `jwt-rfc7519-summary.md` for explanations.

---

## Glossary

These terms are defined normatively in the spec — whenever they appear capitalised, they have these precise meanings.

| Term | Plain English Explanation |
|------|---------------------------|
| **OpenID Provider (OP)** | The server that handles login and knows who the user is. It authenticates the user and issues tokens. Think: Google, Microsoft, or your company's login server. |
| **Relying Party (RP)** | Your application — the one that wants to know who the user is. It *relies* on the OpenID Provider to verify the user's identity. |
| **End-User** | The actual human being who is logging in. |
| **Authentication** | The process of proving who the End-User is — typically via password, biometric, etc. |
| **ID Token** | 🔑 A JWT issued by the OpenID Provider that contains verified information about who the End-User is and how they logged in. This is OpenID Connect's core artifact. |
| **Access Token** | A credential (often a JWT) that allows the Relying Party to access protected resources (e.g. call an API on the user's behalf). |
| **Authorization Code** | A short-lived, one-time code returned to the RP after login, which the RP exchanges for actual tokens. Keeps tokens off the browser. |
| **Refresh Token** | A longer-lived token used to get new Access Tokens without making the user log in again. |
| **Claim** | 🔑 A piece of information about the End-User inside a token — e.g. their name, email, or user ID. |
| **UserInfo Endpoint** | An API endpoint the RP can call (using an Access Token) to retrieve additional claims about the End-User beyond what's in the ID Token. |
| **Scope** | A label that defines what information or permissions are being requested. The `openid` scope is *required* to trigger OpenID Connect. Other scopes like `profile` or `email` request additional user claims. |
| **Authorization Server** | The server that grants tokens. In OpenID Connect, this is the OpenID Provider. |
| **Authorization Endpoint** | The URL the RP sends the user to when login begins. |
| **Token Endpoint** | The URL the RP calls (server-to-server) to exchange an Authorization Code for tokens. |
| **Authorization Code Flow** | The most common and secure flow: RP gets a code, exchanges it for tokens via a back-channel request. |
| **Implicit Flow** | An older, less secure flow where tokens are returned directly to the browser. Now largely deprecated. |
| **Hybrid Flow** | A mix: some tokens come directly from the Authorization Endpoint, others from the Token Endpoint. |
| **Nonce** | A random, one-time value the RP puts in the request. The OP includes it in the ID Token, allowing the RP to detect replay attacks. |
| **Subject Identifier (`sub`)** | A unique ID for the End-User within the context of the OP. Stable and never reassigned. |
| **Issuer Identifier** | A secure HTTPS URL that uniquely identifies the OP. Used to verify tokens came from the right place. |
| **Pairwise Pseudonymous Identifier (PPID)** | A privacy feature: the OP gives each Relying Party a *different* user ID for the same user, so RPs cannot track users across different services. |
| **Request Object** | 🔑 A JWT that packages up the authentication request parameters. Allows the request to be signed and/or encrypted. |
| **Essential Claim** | A claim the RP has declared it *must* receive for the flow to succeed (e.g. the user's email). |
| **Voluntary Claim** | A claim the RP would like but doesn't strictly require. |
| **Self-Issued OpenID Provider** | A special mode where the user acts as their own OP — typically for decentralised identity use cases. |
| **Authentication Context Class Reference (`acr`)** | A value describing *how strongly* the user was authenticated (e.g. password only vs. password + second factor). |
| **Entity** | Anything with a distinct, identifiable existence. An End-User is a type of Entity. |
| **Identity** | The set of attributes (claims) related to an Entity. |
| **Personally Identifiable Information (PII)** | Any information that can identify a real person — name, email, phone number, etc. |

---

## What is OpenID Connect?

OpenID Connect (OIDC) is an **identity layer built on top of OAuth 2.0**. Where OAuth 2.0 is about authorising access to resources, OpenID Connect answers a different question: **"Who is this user?"**

It standardises how an application (the Relying Party) can ask a trusted server (the OpenID Provider) to authenticate a user and return verified information about them.

### How it relates to OAuth 2.0
OAuth 2.0 handles *authorisation* but deliberately says nothing about *identity*. OpenID Connect fills that gap by:
- Adding an `openid` scope to the OAuth 2.0 request
- Returning an **ID Token** (alongside the standard OAuth Access Token)
- Defining the **UserInfo Endpoint** for fetching additional profile data

> If you think of OAuth 2.0 as a hotel key card system (it lets you into specific rooms), OpenID Connect is the system that tells you *whose name is on the reservation*.

---

## The ID Token 🔑

> **JWT background needed here.** The ID Token is a signed JWT. Understanding JWT structure (header, payload, signature) and registered claims (`iss`, `sub`, `aud`, `exp`, `iat`) is essential to understanding this section.

The ID Token is the heart of OpenID Connect. It is a **signed JWT** issued by the OpenID Provider that the Relying Party can trust.

Key claims inside an ID Token:

| Claim | Meaning |
|-------|---------|
| `iss` | The Issuer — the URL of the OpenID Provider that created this token |
| `sub` | The Subject — a unique, stable ID for this user at this OP |
| `aud` | The Audience — the Client ID of the Relying Party this token is for |
| `exp` | Expiry — when this token stops being valid |
| `iat` | Issued At — when this token was created |
| `auth_time` | When the user actually authenticated (logged in) |
| `nonce` | The nonce value sent by the RP — proves the token is fresh and for this request |
| `acr` | Authentication Context Class Reference — describes the strength of authentication |
| `amr` | Authentication Methods References — list of methods used (e.g. `["pwd", "otp"]`) |

When the RP receives an ID Token, it must validate it — checking the signature, issuer, audience, expiry, and nonce. This validation relies entirely on JWT processing rules.

---

## The Three Authentication Flows

### 1. Authorization Code Flow (recommended)
The safest option. Tokens are never exposed to the browser.

```
User → RP → OP (login page) → Authorization Code → RP back-channel → Tokens
```

Steps:
1. RP redirects the user to the OP's Authorization Endpoint with an `openid` scope (and others as needed)
2. OP authenticates the user and asks for consent
3. OP redirects back to the RP with a short-lived **Authorization Code**
4. RP makes a direct server-to-server call to the Token Endpoint, exchanging the code for an **ID Token** and **Access Token**
5. RP validates the ID Token 🔑

The code exchange happens over a secure back channel — tokens are never visible to the browser or in URLs.

### 2. Implicit Flow (legacy — avoid for new systems)
Tokens are returned directly in the browser redirect URL. Simpler but less secure because tokens appear in browser history and referrer headers. Largely replaced by the Code Flow with PKCE for public clients.

### 3. Hybrid Flow
A combination: the Authorization Code and some tokens come from the Authorization Endpoint; the remaining tokens come from the Token Endpoint. Useful for specific scenarios where the client needs immediate access to an ID Token but also wants a code for back-channel exchange.

---

## Claims and the UserInfo Endpoint

### Standard Claims
OpenID Connect defines a set of standard claims that can be requested:

| Scope | Claims Returned |
|-------|----------------|
| `profile` | `name`, `family_name`, `given_name`, `birthdate`, `picture`, `locale`, etc. |
| `email` | `email`, `email_verified` |
| `address` | `address` (a structured object with street, city, country, etc.) |
| `phone` | `phone_number`, `phone_number_verified` |

### How to Request Claims
There are two ways:
- **Via scope** — include scope values like `profile email` in the request for a convenient bundle of claims
- **Via the `claims` parameter** — 🔑 a JSON object (optionally inside a Request Object JWT) specifying exactly which claims you want and whether they are Essential or Voluntary

### UserInfo Endpoint
After receiving an Access Token, the RP can call the UserInfo Endpoint to retrieve claims about the user. The response can be plain JSON or a 🔑 signed/encrypted JWT. The claims in the UserInfo response must be consistent with the ID Token.

---

## Passing Requests as JWTs 🔑

> **JWT background strongly needed here.** This entire section deals with signing and encrypting the authentication request itself.

OpenID Connect allows the RP to bundle all its request parameters into a **Request Object** — a JWT — rather than plain URL parameters. This enables:
- **Signed requests** — the OP can verify the request really came from this RP and hasn't been altered
- **Encrypted requests** — sensitive request parameters are hidden from the browser
- **Request by Reference** — the JWT is hosted at a URL (`request_uri`) and fetched by the OP, keeping the redirect URL clean

Signed Request Objects use JWS; encrypted ones use JWE. The validation rules follow standard JWT processing. 🔑

---

## Subject Identifier Types

The OP can assign user identifiers in two ways:

**Public identifiers** — the same `sub` value is given to all Relying Parties for a given user. Simple, but allows RPs to correlate users across services.

**Pairwise identifiers (PPID)** — each RP gets a *different* `sub` value for the same user. Computed using the RP's Sector Identifier and a secret held by the OP. Protects user privacy by preventing cross-site tracking.

---

## Client Authentication

When the RP calls the Token Endpoint, it must prove its identity. OpenID Connect supports several methods:
- **client_secret_basic** — HTTP Basic Auth with client credentials
- **client_secret_post** — credentials in the POST body
- **client_secret_jwt** — 🔑 a JWT signed with a shared secret, sent as an assertion
- **private_key_jwt** — 🔑 a JWT signed with the RP's private key (strongest option)
- **none** — for public clients (e.g. mobile apps) that cannot hold secrets

The JWT-based methods are more secure because the assertion is cryptographically bound to the specific request.

---

## Signatures and Encryption 🔑

> **JWT background needed throughout this section.**

OpenID Connect uses JWS and JWE extensively:
- ID Tokens are signed with the OP's private key (JWS) so the RP can verify them using the OP's public key
- Sensitive responses (ID Tokens, UserInfo) can optionally be encrypted (JWE) so only the RP can read them
- Keys should be rotated periodically; the OP publishes its public keys at a JWKS (JSON Web Key Set) endpoint

Signing order matters: always sign first, then encrypt. This way, the signature is protected inside the encryption layer.

---

## Offline Access and Refresh Tokens

If the RP needs to act on the user's behalf while they're not present (e.g. background data sync), it requests the `offline_access` scope. The OP then returns a **Refresh Token** alongside the Access Token.

Refresh Tokens are long-lived and sensitive. They must be stored securely. The RP uses them to obtain new Access Tokens when the current one expires — without requiring the user to log in again.

---

## Security and Privacy Highlights

**Security concerns:**
- Tokens should travel only over HTTPS
- Access Tokens must be short-lived to limit damage if stolen
- The `nonce` claim is critical for preventing replay attacks 🔑
- Signed requests (Request Objects) protect against request tampering 🔑
- Token substitution attacks — always check `aud` and `sub` match expected values 🔑

**Privacy concerns:**
- Minimise the claims you request — don't ask for more than you need
- Use Pairwise Subject Identifiers to prevent cross-service user tracking
- Be cautious about passing PII in request parameters (they may appear in server logs)
- Inform users what data is being shared and why (consent UI)

---

## Where JWT Knowledge is Required — Summary

| Section | Why JWT matters |
|---------|----------------|
| **ID Token** | The ID Token *is* a JWT — you must understand its structure to validate it |
| **ID Token validation** | Requires checking JWT signature, `exp`, `aud`, `iss`, `nonce` claims |
| **Request Objects** | Authentication requests can be packaged as signed/encrypted JWTs |
| **Client Authentication (`client_secret_jwt`, `private_key_jwt`)** | Client credentials sent as signed JWTs |
| **UserInfo Response** | May be returned as a signed/encrypted JWT rather than plain JSON |
| **Signing and Encryption** | Uses JWS and JWE — the underlying standards that JWT is built on |
| **Nonce claim** | JWT claim used to bind the token to a specific request and prevent replay |

---

## Quick Analogy

OpenID Connect is like checking into a hotel:

- The **End-User** is the guest
- The **OpenID Provider** is the government that issued the passport
- The **ID Token** is the passport — a tamper-proof document signed by a trusted authority
- The **Relying Party** is the hotel receptionist who checks the passport
- The **Access Token** is the room key — proves you're allowed in, but doesn't say who you are
- The **UserInfo Endpoint** is the hotel's call to the passport database to get extra details
- The **Authorization Code Flow** is the secure process of verifying the passport before handing over the room key

---

---

# Part 2: OIDC in Practice — Flows, Roles, and Real Examples

> This section answers: **Who builds what? What does the server do vs the client? What is the difference between a JWT and an ID Token? And what does the full flow actually look like, step by step?**

---

## The Cast of Characters — Who Implements What?

Before diving into flows, it helps to be concrete about who the players are in a real system.

| Role | OIDC Term | Real-world example | What they build / operate |
|------|-----------|--------------------|---------------------------|
| The user's browser or app | End-User's User Agent | Chrome, iOS app, React SPA | Navigates URLs, stores cookies/tokens |
| **Your web app** | Relying Party (RP) | `myapp.com` — a SaaS product | The **client** side of OIDC |
| **The login service** | OpenID Provider (OP) | Google, Auth0, Okta, your own auth server | The **server** side of OIDC |
| Your API (optional) | Resource Server | `api.myapp.com` | Validates Access Tokens on incoming requests |

In a typical "Login with Google" scenario:
- **Google** is the OpenID Provider
- **Your app** is the Relying Party
- **The user** is the End-User

In a scenario where your company builds its own auth server (using a library like Keycloak, Auth0, or a custom implementation):
- **Your auth server** is the OpenID Provider — it **generates JWTs**
- **Your frontend/backend app** is the Relying Party — it **verifies JWTs**

---

## JWT vs ID Token — What's the Difference?

This is one of the most common points of confusion.

```
JWT is the FORMAT.
ID Token is the PURPOSE.

An ID Token is always a JWT.
But not every JWT is an ID Token.
```

Think of it like this:

| Concept | Analogy | In OIDC |
|---------|---------|---------|
| JWT | The word "document" | The container format — a signed JSON blob |
| ID Token | A "passport" | A JWT with specific required claims about identity |
| Access Token | A "key card" | Often a JWT, but used for *authorisation*, not identity |

### ID Token: what makes it special
An ID Token is a JWT that **must** contain these claims:

```json
{
  "iss": "https://accounts.google.com",     // who issued it
  "sub": "1234567890",                       // who the user IS (their stable ID)
  "aud": "my-app-client-id",                 // who it was issued FOR (your app)
  "exp": 1700000000,                         // when it expires
  "iat": 1699996400,                         // when it was issued
  "nonce": "abc123xyz"                       // ties the token to your specific request
}
```

Plus optional identity claims like `email`, `name`, `picture`, etc.

### Access Token: what makes it different
An Access Token proves **permission**, not identity. It says "this bearer is allowed to call this API." It is often a JWT, but OIDC does not mandate its format — it could be an opaque random string that the resource server validates by calling the OP.

```
ID Token  → answers "WHO is this user?" → used by the Relying Party
Access Token → answers "WHAT can this user do?" → used against APIs / Resource Servers
```

---

## What the Server (OpenID Provider) Must Implement

The OP is responsible for the **generation and signing** of tokens. It never asks the RP to trust a token on faith — it cryptographically proves the token is genuine.

| Responsibility | What it means in practice |
|----------------|--------------------------|
| **Authorization Endpoint** | An HTTPS URL (`/authorize`) that shows the login page and handles user authentication |
| **Token Endpoint** | An HTTPS URL (`/token`) that exchanges authorization codes for tokens |
| **UserInfo Endpoint** | An HTTPS URL (`/userinfo`) that returns additional user claims when given a valid Access Token |
| **JWKS Endpoint** | An HTTPS URL (`/.well-known/jwks.json`) that publishes the OP's public signing keys |
| **Discovery Endpoint** | An HTTPS URL (`/.well-known/openid-configuration`) that describes the OP's capabilities and endpoints |
| **JWT Generation** | The OP **creates** ID Tokens — it signs them with its private key |
| **Key Management** | The OP holds the **private** signing keys and publishes the corresponding **public** keys |
| **User Authentication** | Verifying passwords, MFA, biometrics — whatever login method is configured |
| **Consent UI** | Showing the user what data is being shared with the RP |

**The server generates JWTs. It does NOT verify its own ID Tokens** (that's the RP's job).

---

## What the Client (Relying Party) Must Implement

The RP never touches private keys or user passwords. Its job is to orchestrate the flow and validate what comes back.

| Responsibility | What it means in practice |
|----------------|--------------------------|
| **Redirect to OP** | Build the `/authorize` URL with correct params and redirect the user |
| **Handle the callback** | Receive the authorization code at your redirect URI |
| **Exchange code for tokens** | POST to `/token` with the code + your client credentials |
| **Fetch public keys** | Download the OP's JWKS (public keys) to verify signatures |
| **Verify the ID Token** | Validate signature, `iss`, `aud`, `exp`, `nonce` — **the RP verifies JWTs, it doesn't generate them** |
| **Manage sessions** | Create a local session (e.g. a cookie) so the user doesn't have to log in on every page |
| **Call UserInfo (optional)** | Use the Access Token to fetch extra profile claims |
| **Handle token refresh** | Use the Refresh Token to get new Access Tokens when they expire |
| **State parameter** | Generate and verify a `state` parameter to prevent CSRF attacks |
| **Nonce** | Generate a random nonce, include it in the request, verify it's in the returned ID Token |

**The client verifies JWTs. It does NOT generate them** (except when using JWT-based client authentication).

---

## Flow 1: Authorization Code Flow — Full Step-by-Step

**Scenario:** A user clicks "Login with Google" on `myapp.com`

### Sequence Diagram

```
User (Browser)          myapp.com (RP)              accounts.google.com (OP)
      |                      |                                |
      |  Click "Login"        |                                |
      |--------------------> |                                |
      |                      |  Build /authorize URL          |
      |                      |  with state, nonce, scope      |
      |                      |                                |
      | <--- 302 Redirect --- |                                |
      |   Location: https://accounts.google.com/authorize     |
      |   ?client_id=myapp                                    |
      |   &redirect_uri=https://myapp.com/callback            |
      |   &scope=openid email profile                         |
      |   &response_type=code                                 |
      |   &state=RANDOM_STATE                                 |
      |   &nonce=RANDOM_NONCE                                 |
      |                      |                                |
      |----------------------------------------------------> |
      |                                                       |
      |              [User sees Google login page]            |
      |              [User enters credentials]                |
      |              [Google shows consent screen]            |
      |              [User clicks "Allow"]                    |
      |                                                       |
      | <--------------------------------------------------- |
      |   302 Redirect to:                                    |
      |   https://myapp.com/callback                          |
      |   ?code=AUTH_CODE_xyz                                 |
      |   &state=RANDOM_STATE                                 |
      |                      |                                |
      |--------------------> |                                |
      |   GET /callback      |                                |
      |   ?code=AUTH_CODE    |                                |
      |   &state=STATE       |                                |
      |                      |                                |
      |                      | Verify state matches           |
      |                      |                                |
      |                      | POST /token                    |
      |                      | grant_type=authorization_code  |
      |                      | code=AUTH_CODE_xyz             |
      |                      | client_id=myapp                |
      |                      | client_secret=SECRET           |
      |                      | redirect_uri=...               |
      |                      |------------------------------> |
      |                      |                                |
      |                      |   {                            |
      |                      |     "id_token": "eyJ...",      |
      |                      |     "access_token": "eyJ...",  |
      |                      |     "token_type": "Bearer",    |
      |                      |     "expires_in": 3600,        |
      |                      |     "refresh_token": "..."     |
      |                      |   }                            |
      |                      | <------------------------------ |
      |                      |                                |
      |                      | Validate ID Token:             |
      |                      | - Fetch JWKS public keys       |
      |                      | - Verify signature             |
      |                      | - Check iss = Google           |
      |                      | - Check aud = myapp            |
      |                      | - Check exp not passed         |
      |                      | - Check nonce matches          |
      |                      |                                |
      |                      | ✅ Token valid! Create session |
      |                      |                                |
      | <--- 302 /dashboard  |                                |
      |   Set-Cookie: session|                                |
      |                      |                                |
      | GET /dashboard       |                                |
      |--------------------> |                                |
      |                      |                                |
      | <--- HTML page ----- |                                |
```

### What each URL parameter means

**Step 1 — RP builds the authorization URL:**

```
https://accounts.google.com/authorize
  ?client_id=myapp-client-id-123       ← who is asking
  &redirect_uri=https://myapp.com/cb   ← where to send the user back
  &scope=openid email profile          ← what info is being requested
  &response_type=code                  ← "give me a code, not tokens directly"
  &state=xK9mQ2pL                      ← CSRF protection (RP generates, RP verifies)
  &nonce=aB3cD4eF                      ← replay protection (goes into ID Token)
```

**Step 2 — OP returns a code:**

```
https://myapp.com/cb
  ?code=4/0AfJohXk...                  ← the authorization code (short-lived, one-use)
  &state=xK9mQ2pL                      ← echoed back so RP can verify it matches
```

**Step 3 — RP exchanges code for tokens (server-to-server, never in browser):**

```http
POST https://oauth2.googleapis.com/token
Content-Type: application/x-www-form-urlencoded

grant_type=authorization_code
&code=4/0AfJohXk...
&client_id=myapp-client-id-123
&client_secret=my-secret-value
&redirect_uri=https://myapp.com/cb
```

**Step 4 — OP responds with tokens:**

```json
{
  "id_token": "eyJhbGciOiJSUzI1NiJ9.eyJpc3MiOiJodHRwczovL2FjY291bnRzLmdvb2dsZS5jb20iLCJzdWIiOiIxMjM0NTY3ODkwIiwiYXVkIjoibXlhcHAtY2xpZW50LWlkLTEyMyIsImV4cCI6MTcwMDAwMDAwMCwiaWF0IjoxNjk5OTk2NDAwLCJub25jZSI6ImFCM2NENGVGIiwiZW1haWwiOiJhbGljZUBleGFtcGxlLmNvbSIsIm5hbWUiOiJBbGljZSBTbWl0aCJ9.SIGNATURE",
  "access_token": "ya29.A0AfH6SM...",
  "token_type": "Bearer",
  "expires_in": 3600,
  "refresh_token": "1//0gLd..."
}
```

**Step 5 — RP decodes and validates the ID Token (it's a JWT):**

```
eyJhbGciOiJSUzI1NiJ9          ← Header (base64url decoded: {"alg":"RS256"})
.
eyJpc3MiOiJodHRwczov...        ← Payload (base64url decoded — the claims)
.
SIGNATURE                       ← Verified against Google's public key from JWKS
```

Decoded payload:
```json
{
  "iss": "https://accounts.google.com",   ✅ matches expected issuer
  "sub": "1234567890",                     ← Alice's stable Google user ID
  "aud": "myapp-client-id-123",           ✅ matches our client ID
  "exp": 1700000000,                       ✅ not yet expired
  "iat": 1699996400,
  "nonce": "aB3cD4eF",                    ✅ matches nonce we sent
  "email": "alice@example.com",
  "name": "Alice Smith"
}
```

All checks pass → RP creates a session for Alice → she's logged in.

---

## Flow 2: Calling the UserInfo Endpoint

After login, if the RP needs more claims than what's in the ID Token:

```
myapp.com (RP)                         accounts.google.com (OP)
      |                                          |
      |  GET /userinfo                           |
      |  Authorization: Bearer ya29.A0AfH6SM... |
      |---------------------------------------->|
      |                                          |
      |  {                                       |
      |    "sub": "1234567890",                  |
      |    "name": "Alice Smith",                |
      |    "email": "alice@example.com",         |
      |    "picture": "https://...",             |
      |    "locale": "en-GB"                     |
      |  }                                       |
      |<-----------------------------------------|
```

The Access Token acts as a "bearer credential" — whoever holds it can call the endpoint. This is why Access Tokens must be kept secret and be short-lived.

---

## Flow 3: Refreshing an Expired Access Token

Access Tokens are intentionally short-lived (often 1 hour). When they expire, the RP uses the Refresh Token to get a new one — silently, without interrupting the user.

```
myapp.com (RP)                         accounts.google.com (OP)
      |                                          |
      |  POST /token                             |
      |  grant_type=refresh_token                |
      |  refresh_token=1//0gLd...                |
      |  client_id=myapp-client-id-123           |
      |  client_secret=my-secret-value           |
      |---------------------------------------->|
      |                                          |
      |  {                                       |
      |    "access_token": "ya29.NEW_TOKEN...",  |
      |    "expires_in": 3600,                   |
      |    "token_type": "Bearer"                |
      |  }                                       |
      |<-----------------------------------------|
```

The user never sees this. The RP just gets a fresh Access Token and carries on.

---

## Flow 4: Protecting an API with OIDC Tokens

When your RP calls your own API server, it passes the Access Token. The API server validates it.

```
Browser (User)        myapp.com (RP)          api.myapp.com         accounts.google.com
      |                     |                       |                       |
      | Use app feature      |                       |                       |
      |------------------->  |                       |                       |
      |                      |  GET /api/data        |                       |
      |                      |  Authorization:       |                       |
      |                      |  Bearer ACCESS_TOKEN  |                       |
      |                      |---------------------->|                       |
      |                      |                       |                       |
      |                      |                       | Validate token:       |
      |                      |                       | - Fetch JWKS          |
      |                      |                       |---------------------->|
      |                      |                       |  Public keys (JWKS)   |
      |                      |                       |<----------------------|
      |                      |                       |                       |
      |                      |                       | - Verify signature    |
      |                      |                       | - Check exp           |
      |                      |                       | - Check aud = api     |
      |                      |                       | ✅ Valid!              |
      |                      |                       |                       |
      |                      |  { data: [...] }      |                       |
      |                      |<----------------------|                       |
      |  { data: [...] }     |                       |                       |
      |<-------------------- |                       |                       |
```

Note: The API server **verifies** the Access Token JWT — it does not generate it. Only the OP generates tokens.

---

## Complete Role Summary

```
┌────────────────────────────────────────────────────────────────────┐
│                    OPENID PROVIDER (e.g. Google)                   │
│                                                                    │
│  GENERATES:                                                        │
│    ✦ ID Tokens (signed JWTs proving who the user is)              │
│    ✦ Access Tokens (to call UserInfo and APIs)                     │
│    ✦ Refresh Tokens (to get new Access Tokens)                     │
│    ✦ Authorization Codes (one-time codes to exchange for tokens)   │
│                                                                    │
│  SIGNS WITH:  its own PRIVATE key (kept secret forever)           │
│  PUBLISHES:   its PUBLIC key at /.well-known/jwks.json            │
│  OPERATES:    /authorize, /token, /userinfo, /jwks.json endpoints  │
└────────────────────────────────────────────────────────────────────┘

┌────────────────────────────────────────────────────────────────────┐
│                    RELYING PARTY (your app)                        │
│                                                                    │
│  VERIFIES (does NOT generate):                                     │
│    ✦ ID Tokens — checks signature using OP's public key           │
│    ✦ state param — to prevent CSRF                                │
│    ✦ nonce — to prevent replay attacks                            │
│                                                                    │
│  MANAGES:                                                          │
│    ✦ User sessions (after successful login)                        │
│    ✦ Storing/refreshing Access Tokens                              │
│    ✦ Calling UserInfo endpoint when needed                         │
│                                                                    │
│  DOES NOT:  handle passwords, sign JWTs (normally), see           │
│             the OP's private keys                                  │
└────────────────────────────────────────────────────────────────────┘

┌────────────────────────────────────────────────────────────────────┐
│                    RESOURCE SERVER (your API)                      │
│                                                                    │
│  VERIFIES (does NOT generate):                                     │
│    ✦ Access Tokens — checks signature using OP's public key       │
│    ✦ aud claim — confirms the token is meant for this API         │
│    ✦ exp claim — confirms the token hasn't expired                │
│                                                                    │
│  TRUSTS: only the OP's public keys (fetched from JWKS endpoint)   │
└────────────────────────────────────────────────────────────────────┘
```

---

## ID Token vs JWT — Final Clarity

```
Every ID Token is a JWT.
Not every JWT is an ID Token.

                    JWTs
        ┌───────────────────────────┐
        │                           │
        │   ┌─────────────────┐     │
        │   │   ID Token      │     │
        │   │  (identity)     │     │
        │   └─────────────────┘     │
        │                           │
        │   ┌─────────────────┐     │
        │   │  Access Token   │     │
        │   │  (permission)   │     │
        │   └─────────────────┘     │
        │                           │
        │   ┌─────────────────┐     │
        │   │  Request Object │     │
        │   │  (OIDC request) │     │
        │   └─────────────────┘     │
        │                           │
        │   + any other signed      │
        │     JSON you create       │
        └───────────────────────────┘

The ID Token is THE JWT you care about most in OIDC.
It is what proves your user is who they say they are.
```

---

## Putting It All Together — The Mental Model

When you implement "Login with [Any Provider]", remember:

1. **You (RP) redirect → they (OP) authenticate → code comes back to you**
2. **You exchange the code server-side → you get tokens**
3. **The ID Token is a signed JWT — you verify it, you don't generate it**
4. **The signature proves it really came from the OP and wasn't tampered with**
5. **Once verified, create your own session — the JWT's job is done**
6. **The Access Token is for calling APIs — it proves permission, not identity**
7. **Refresh Tokens keep the user logged in without bothering them**

The OP is the single source of truth for identity. Your app is a consumer of that truth.
