# Export compliance

ToolKit ships no proprietary encryption. It uses Apple system frameworks: HTTPS for the HTTP tools and CommonCrypto for the hash, AES, and key-derivation tools.

## Info.plist

`ITSAppUsesNonExemptEncryption` is not set. Do not add it. The value must come from the App Store Connect answer below, so a build does not hide the question.

## App Store Connect answer

1. Open the build in App Store Connect.
2. Answer **Does your app use encryption?** with **Yes**.
3. Choose **Standard encryption algorithms instead of, or in addition to, using or accessing the encryption within Apple's operating system**.
4. Confirm the app does not use proprietary or non-standard encryption.

This is the mass-market self-classification path (US EAR 5D992.c). It needs no CCATS.

## Annual self-classification report

File the annual report with BIS and NSA. Include the App Store name, version, and the note that encryption is limited to Apple-provided HTTPS and CommonCrypto.

- BIS: `crypt@bis.doc.gov`
- NSA: `enc@nsa.gov`

Reference: <https://www.bis.doc.gov/index.php/policy-guidance/encryption>

## Review note

Plain HTTP is allowed (`NSAllowsArbitraryLoads`) because `http-client` is a developer HTTP client. The reviewer note should say: "The HTTP tools connect only to URLs the user enters. No data is sent to ToolKit servers."

This document is an engineering checklist, not legal advice.
