#!/usr/bin/env python
import base64
import json
import sys

def decode_part(part):
    padded = part + '=' * (4 - len(part) % 4)
    decoded = base64.urlsafe_b64decode(padded)
    return json.loads(decoded)

def main():
    if len(sys.argv) < 2:
        print("Usage: python3 jwt.py <token>", file=sys.stderr)
        sys.exit(1)

    token = sys.argv[1].strip()
    parts = token.split('.')

    if len(parts) < 2:
        print("Error: doesn't look like a JWT", file=sys.stderr)
        sys.exit(1)

    for label, part in zip(['Header', 'Payload'], parts):
        try:
            data = decode_part(part)
            print(f"\n--- {label} ---")
            print(json.dumps(data, indent=2))
        except Exception as e:
            print(f"Error decoding {label}: {e}", file=sys.stderr)

if __name__ == '__main__':
    main()
