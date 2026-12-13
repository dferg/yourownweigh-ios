# Security

## Reporting a vulnerability

Please do not open a public issue for a security problem.

Report it privately through GitHub: on this repository's **Security** tab, choose
**Report a vulnerability**. Include the app version, what an attacker could do,
and the steps to reproduce it.

This is a project maintained in spare time. You should get a reply within about
a week. Only the latest release is supported.

## What the app handles

- **The Sync API password** is stored in the device keychain. It is sent only to
  the server address you entered, and the app does not follow redirects.
- **Readings** are cached on the device and written to Apple Health. They are
  fetched from your server and are not sent to any other service.
- **Push wake-ups**, if you turn them on, travel through Apple's push service
  and carry no reading data.
- **Private certificates** you add are trusted for the server connection only,
  and the host name is still checked.

Over plain `http://` the password and readings travel unencrypted. That is a
documented limit of the setup, not a vulnerability in the app.
