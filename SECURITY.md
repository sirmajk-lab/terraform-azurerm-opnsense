# Security policy

## Reporting a vulnerability

Please **do not open a public issue** for security problems in this module
(for example a default that exposes the firewall, a secret leaking into state
or logs, or an unsafe bootstrap step).

Report it privately instead:

1. Use GitHub private vulnerability reporting:
   **Security → Report a vulnerability** in this repository, or
2. if that is not possible, e-mail **jbrodziak@icloud.com** with
   "SECURITY: terraform-azurerm-opnsense" in the subject.

Include the module version, the affected input or file and the steps to
reproduce. You will get a reply within five business days. Please give us a
reasonable time to release a fix before any public disclosure.

## Scope

This policy covers the Terraform code and scripts in this repository.
Vulnerabilities in OPNsense itself go to the OPNsense project
(<https://opnsense.org>), in FreeBSD to the FreeBSD security team, and in
Microsoft Azure to the Microsoft Security Response Center.

## Supported versions

Until v1.0.0 only the latest release gets fixes.
