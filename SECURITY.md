# Security Policy

## Project status

Besiro is in early development. There is no production-supported release, signed
installer, or security update guarantee yet.

The default signaling endpoint currently uses plain HTTP for development and
connectivity testing. Do not send production credentials or sensitive session
metadata through an HTTP deployment. A real deployment should provide
HTTPS/WSS, a trusted certificate, restricted database access, and unique
secrets.

## Reporting a vulnerability

Do not open a public issue containing exploit details, credentials, private
keys, device identifiers, or captured desktop content.

Use GitHub's private vulnerability reporting for this repository when it is
available. If private reporting is unavailable, contact
[@leoncheng2030](https://github.com/leoncheng2030) through GitHub and provide
only a short summary until a private channel is established.

Please include:

- affected component and version or commit;
- platform and deployment mode;
- impact and prerequisites;
- minimal reproduction steps;
- suggested mitigation, if known.

See [docs/SECURITY.md](docs/SECURITY.md) for the current threat model and
deployment limitations.
