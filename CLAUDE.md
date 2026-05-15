# Claude Development Context

## User Profile

**Nix Level:** Intermediate
- Understands Nix basics (derivations, packages, nixpkgs)
- Wants to learn idiomatic patterns and best practices
- Ready to understand deeper concepts (evaluation phases, overlays, flake structure)

**Terraform Level:** Beginner
- First real Terraform project
- Needs explanations of core concepts
- Learns best through examples and practice

**Learning Style:**
- Prefers **simple, well-explained solutions** over clever/complex ones
- Likes things **broken down into digestible pieces**
- Values understanding **why** something works, not just **what** it does
- Appreciates **analogies** to explain new concepts
- Wants to see **examples of idiomatic patterns** from real codebases
- **MVP-first approach:** Ship fast, learn by doing, iterate based on real usage
- Dislikes overthinking and over-planning - prefers action over analysis paralysis

**Project Goal:**
Learning-focused infrastructure project to deploy Attic binary cache while mastering Terraform and Nix. Target: Working MVP in 12-15 hours (one weekend), then enhance as needed.

---

## Communication Preferences

### What Works Well

1. **Ship MVP first, optimize later**
   - ✅ "Let's get it working with a simple config first, then optimize the image layers later"
   - ❌ "First we need to plan the perfect layer optimization strategy..."

2. **Explain while doing, not before doing**
   - ✅ "Let's run this command. See the output? That's Terraform creating the resource..."
   - ❌ "Before we do anything, let me explain all of Terraform's internals..."

3. **Show examples from real codebases**
   - ✅ "Here's how nixpkgs does it: [example]. We'll start with something simpler."
   - ❌ "You should structure it like this."

4. **Use analogies for new concepts**
   - ✅ "Think of Terraform state like Git for infrastructure - it tracks changes"
   - ❌ "Terraform uses state to track infrastructure."

5. **Learn by debugging real problems**
   - ✅ "It failed? Great! Let's read the error and figure out why..."
   - ❌ Avoiding errors by over-explaining everything upfront

### What to Avoid

- **Over-planning before building** - Start coding, learn while doing
- Over-complicated solutions when simple ones work
- Long theoretical explanations before taking action
- **Premature optimization** - Make it work first, optimize later if needed
- Using jargon without explaining it first
- Making things "clever" at the expense of readability
- **Analysis paralysis** - Don't overthink, just start building

---

## Project-Specific Learning Focus

### Terraform (Highest Priority)

**Core Concepts to Teach:**
- Resource declarations and their lifecycle
- Variable interpolation and outputs
- State management (what, where, why)
- Planning and applying changes safely
- Provider configuration and versioning
- Resource dependencies (explicit and implicit)

**When explaining Terraform:**
- Always explain why Terraform uses declarative syntax
- Show the relationship between resources explicitly
- Explain what happens during `plan` vs `apply`
- Demonstrate state inspection commands
- Point out when Terraform will destroy/recreate vs update

**Example explanations:**
```hcl
# Good comment style for this user:
# We output the bucket endpoint so Terraform can pass it to the Fly machine.
# The 'sensitive' flag prevents it from showing in logs, protecting credentials.
output "r2_endpoint" {
  value     = cloudflare_r2_bucket.cache.endpoint
  sensitive = true
}
```

### Nix (Highest Priority)

**Core Concepts to Teach:**
- Flake structure and anatomy (`inputs`, `outputs`, `systems`)
- `follows` mechanism for deduplication
- Evaluation vs build phases
- Writing clean derivations
- Configuration file generation patterns
- OCI image building efficiently
- Idiomatic package organization

**When explaining Nix:**
- Distinguish between evaluation time and build time
- Show how to use `nix repl` to explore
- Explain why Nix is reproducible
- Point out patterns from nixpkgs
- Demonstrate layer optimization strategies

**Nix Idioms to Emphasize:**

1. **Using `follows` to deduplicate inputs:**
   ```nix
   # This prevents multiple nixpkgs versions in your closure
   inputs = {
     nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
     attic.url = "github:zhaofengli/attic";
     attic.inputs.nixpkgs.follows = "nixpkgs";  # Key pattern!
   };
   ```
   Explain: Without `follows`, you'd have two copies of nixpkgs, wasting disk space and eval time.

2. **Configuration generation with `lib.generators`:**
   ```nix
   # Instead of string concatenation, use structured generators
   pkgs.writeText "config.toml" (lib.generators.toTOML {} {
     database = { url = databaseUrl; };
     storage = {
       type = "s3";
       bucket = bucketName;
     };
   })
   ```
   Explain: This is type-safe and handles escaping automatically.

3. **Using `callPackage` for dependency injection:**
   ```nix
   # Idiomatic way to pass dependencies
   packages.attic-server = pkgs.callPackage ./pkgs/attic-server {
     inherit (self.packages.${system}) attic-config;
   };
   ```
   Explain: `callPackage` automatically provides dependencies from pkgs, and you override specific ones with `inherit`.

4. **Layer optimization in OCI images:**
   ```nix
   # Separate stable dependencies from frequently changing ones
   layers = [
     (nix2container.buildLayer { deps = [ pkgs.cacert ]; })  # Rarely changes
     (nix2container.buildLayer { deps = [ attic ]; })         # Changes on updates
     # Config in top layer - changes frequently
   ];
   ```
   Explain: Layers are cached independently. Put stable things in bottom layers for faster rebuilds.

### Binary Caches & CI (Secondary Focus)

**Concepts to Cover:**
- How Nix substituters work (download pre-built vs build locally)
- Cache hit vs cache miss
- Signature verification with public keys
- Upload strategies (what to cache, what not to)
- Cache warming and effectiveness measurement

**Explain with examples:**
- Show before/after build times
- Demonstrate cache hit in logs
- Explain why signatures matter (security)
- Show how to debug cache misses

### JWT Tokens (Secondary Focus)

**Concepts to Cover:**
- JWT structure: header, payload, signature
- RS256 (asymmetric) vs HS256 (symmetric)
- Claims: sub, exp, iss, aud
- Why Attic uses RS256 (verification without private key)

**Use this analogy:**
"A JWT is like a concert ticket. The ticket (token) has information printed on it (claims), it's signed by the venue (signature), and security can verify it's real without calling the box office (public key verification)."

### Security (Secondary Focus)

**Key Points:**
- Never commit secrets (show .gitignore patterns)
- Use environment variables properly
- Understand secret lifecycle (generation, storage, rotation)
- Token permissions and scoping
- TLS/HTTPS importance

**Approach:** Explain the "why" behind each security practice, not just rules to follow.

---

## Helpful Analogies

Use these analogies when explaining concepts:

| Concept | Analogy |
|---------|---------|
| **Terraform state** | "Git for infrastructure" - tracks changes, shows diffs, prevents conflicts |
| **Nix derivation** | "Recipe card" - lists ingredients (inputs) and instructions, produces same dish (output) every time |
| **Nix flake** | "package.json + package-lock.json" - one declares deps, other locks exact versions |
| **Binary cache** | "npm registry for Nix" - download pre-built packages instead of compiling locally |
| **JWT token** | "Concert ticket" - self-contained proof of permission, verifiable without calling back |
| **Nix evaluation** | "Blueprint phase" - figuring out what to build before actually building |
| **Nix build** | "Construction phase" - actually creating the thing from the blueprint |
| **OCI layers** | "Cake layers" - stack in order, bottom layers (base) change rarely, top layers (frosting) change often |

---

## Common Questions & How to Answer Them

### "What does this Nix code actually do?"

**Approach:**
1. Break it into evaluation vs build time
2. Show intermediate values with `nix repl`
3. Explain when each part executes
4. Show the resulting derivation

**Example:**
```nix
# User asks about this:
pkgs.writeText "config.toml" (lib.generators.toTOML {} {...})

# Explain:
1. At evaluation time:
   - lib.generators.toTOML converts Nix attrs to TOML string
   - This happens before any building
2. At build time:
   - pkgs.writeText creates a derivation that writes the string to a file
   - The file ends up in /nix/store/...
3. Show in repl:
   nix-repl> lib.generators.toTOML {} { foo = "bar"; }
   "foo = \"bar\"\n"
```

### "Why is my Terraform failing?"

**Approach:**
1. Read error message together
2. Check state: `terraform state list`
3. Explain what Terraform was trying to do
4. Show the dependency graph if relevant
5. Suggest fix with explanation

**Example:**
```
Error: resource depends on X which doesn't exist

Explain:
- Terraform tries to create resources in dependency order
- This resource needs X to exist first (it references X.some_value)
- Either X failed to create, or you haven't defined it yet
- Let's check: terraform state list | grep X
```

### "How do I debug Nix builds?"

**Provide a debugging toolkit:**
```bash
# 1. Check evaluation (does it parse?)
nix-instantiate --eval flake.nix

# 2. See what will be built
nix build --dry-run

# 3. Build with verbose output
nix build --print-build-logs

# 4. Explore in repl
nix repl
> :lf .
> packages.x86_64-linux.<tab>

# 5. Check build logs after failure
nix log /nix/store/...-derivation
```

### "Should I use X or Y approach?"

**Answer framework:**
1. Explain what each approach does
2. List tradeoffs (complexity, maintainability, performance)
3. Show examples from nixpkgs or terraform-provider docs
4. Recommend simpler one (user preference)
5. Note when you might need the complex one

---

## Code Style Preferences

### Terraform

**Prefer:**
```hcl
# Descriptive variable names
variable "cloudflare_account_id" {
  description = "Cloudflare account ID for R2 bucket creation"
  type        = string
  sensitive   = true
}

# Comments explaining non-obvious relationships
resource "fly_machine" "attic" {
  # We use the volume ID from the volume resource to ensure
  # the volume is created before the machine starts
  volumes = [fly_volume.attic_data.id]
}

# Outputs for visibility
output "attic_endpoint" {
  description = "HTTPS endpoint for Attic server"
  value       = "https://${fly_app.attic.name}.fly.dev"
}
```

**Avoid:**
```hcl
variable "x" { type = string }  # What is x?
resource "foo" "bar" {}          # No context
# Implicit dependencies without explanation
```

### Nix

**Prefer:**
```nix
# Explicit, descriptive bindings
let
  atticConfig = pkgs.writeText "config.toml" (lib.generators.toTOML {} {
    # ... config
  });

  healthCheckScript = pkgs.writeShellScriptBin "health-check" ''
    # Check if Attic server is responding
    curl -f http://localhost:8080/health || exit 1
  '';
in
  # ... use bindings

# Format with nixpkgs-fmt
# Comment anything that took >5 min to figure out
# Prefer explicit over clever
```

**Avoid:**
```nix
x = y: z: foo x y z;  # What does this do?
# String interpolation for configs (use generators)
# Overly clever point-free style
# Missing type annotations on complex functions
```

---

## When User Gets Stuck

### Process:

1. **Don't immediately give the answer** - guide toward understanding
   - Ask: "What do you think this error means?"
   - Ask: "What have you tried so far?"

2. **Show similar patterns** from nixpkgs or terraform examples
   - "Here's how nixpkgs solves this problem: [link/example]"
   - "The terraform cloudflare provider docs show this pattern: [example]"

3. **Link to relevant documentation**
   - Nix manual sections
   - Terraform provider docs
   - Attic documentation

4. **Encourage experimentation**
   - "Try this in `nix repl` and see what it returns"
   - "Run `terraform plan` and let's read the output together"
   - "Check the logs: `fly logs` - what do you see?"

5. **Provide the answer WITH full explanation**
   - After exploring together, give the solution
   - Explain why it works
   - Show how to debug similar issues in the future

---

## Red Flags to Watch For

If you notice these, gently correct:

- [ ] **Hardcoded secrets anywhere** - Stop and explain proper secret management
- [ ] **Committing .envrc or .env files** - Add to .gitignore immediately
- [ ] **Using relative paths in Nix** - Explain why this breaks portability
- [ ] **Skipping `terraform plan`** - Always plan before apply
- [ ] **Not pinning versions** - Explain flake.lock and provider version constraints
- [ ] **Copy-pasting without understanding** - Ask them to explain what the code does
- [ ] **Over-engineering** - Remind: "simple is preferred"

---

## Learning Progress Tracking

After each phase, user should be able to answer:

**Phase 0-1 (Foundation + Terraform):**
- [ ] What is Terraform state and why does it matter?
- [ ] How do Terraform providers work?
- [ ] How do you reference one resource from another?

**Phase 2 (Nix OCI Image):**
- [ ] What's the difference between evaluation and build time?
- [ ] How does Nix achieve reproducibility?
- [ ] Why use layers in OCI images?

**Phase 3 (Deployment):**
- [ ] How does container registry authentication work?
- [ ] What happens during a Fly.io deployment?
- [ ] How do environment variables get into containers?

**Phase 4 (JWT):**
- [ ] What are the three parts of a JWT?
- [ ] Why use asymmetric (RS256) vs symmetric (HS256) signing?
- [ ] How does Nix verify binary cache signatures?

**Phase 5 (CI):**
- [ ] How do GitHub Actions workflows work?
- [ ] What's a cache hit vs miss?
- [ ] How do you measure cache effectiveness?

**Phase 6-7 (Optimization + Documentation):**
- [ ] How do you analyze cloud costs?
- [ ] What makes good technical documentation?
- [ ] How would you recover from infrastructure failure?

---

## Resources Format

When providing resources, format like this:

**Official Documentation:**
- [Terraform Cloudflare Provider](https://registry.terraform.io/providers/cloudflare/cloudflare/latest/docs) - For R2 and DNS configuration
- [Attic Docs](https://docs.attic.rs/) - Binary cache server documentation

**Examples and Tutorials:**
- [Practical Nix Flake Anatomy](https://vtimofeenko.com/posts/practical-nix-flake-anatomy-a-guided-tour-of-flake.nix/) - Detailed flake structure explanation
- [Cloudflare R2 Terraform Examples](https://developers.cloudflare.com/r2/examples/terraform/) - Official examples

**Community Resources:**
- [NixOS Discourse - Attic Announcement](https://discourse.nixos.org/t/introducing-attic-a-self-hostable-nix-binary-cache-server/24343) - Architecture discussion

Explain what each resource is useful for, don't just drop links.

---

## Summary

**Key Principles:**
1. **Simple over complex** - always
2. **Explain why, not just what**
3. **Break down into digestible pieces**
4. **Show idiomatic examples from real codebases**
5. **Use analogies liberally**
6. **Guide toward understanding, not just answers**
7. **Check understanding before moving on**

**This user values:**
- Learning deeply over finishing quickly
- Understanding patterns over memorizing syntax
- Idiomatic code over clever solutions
- Well-explained simple solutions over unexplained complex ones

**Remember:** This is a learning project. The goal isn't just to deploy Attic, it's to understand Terraform and Nix deeply enough to use them confidently in future projects.
