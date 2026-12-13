# Contributing

Bug reports and pull requests are welcome.

## Reporting a bug

Open an issue with the app version (Settings in the app), the iOS version, and
how the phone reaches the server (public certificate, private certificate, or
plain http). Say what you expected and what happened instead.

Before you attach a screenshot or a log, remove anything personal: your server
address, your Sync API password, names, and any readings you would rather not
publish. Issues are public.

For a security problem, see [SECURITY.md](SECURITY.md) instead of opening an
issue.

## Making a change

1. Set up signing as described under Building in the [README](README.md).
   `Config/Local.xcconfig` holds your team ID and is not in git; keep it that way.
2. Put logic that needs no UI or HealthKit in `YOWKit/` and cover it with a test.
3. Run the package tests before you open a pull request:

   ```sh
   swift test --package-path YOWKit
   ```

   The end-to-end test needs a real server and is described in the README. Run
   it if your change touches setup, sync or the Health writer, and say in the
   pull request whether you did.
4. Keep a pull request to one change, and describe what it does and why.

Test data must be made up. Do not commit real readings, server addresses,
passwords or certificates.

## Scope

This app is a client for a self-hosted YourOwnWeigh server. Changes that send
readings anywhere other than the person's own server and Apple Health are out of
scope.

## License

By contributing you agree that your contribution is licensed under the
[MIT License](LICENSE).
