# Zitadel, patched

The official [Zitadel](https://github.com/zitadel/zitadel) release pinned in
`UPSTREAM` plus the patches in `patches/`. For the fixes we cannot wait for;
this is not a fork.

| Patch | Why | Gone when |
| --- | --- | --- |
| `0001` resend an invalidated invite code | after an expired code was tried, or a wrong one three times, "Resend Code" in the login v1 sent nothing ([#12945](https://github.com/zitadel/zitadel/issues/12945)) | [#13099](https://github.com/zitadel/zitadel/pull/13099) is released |
| `0002` confirm "Resend Code" | the page looked the same after the click, whether or not a mail was sent | upstream has it |

With no patch left, deploy the official image again and archive this repository.

## Build

Needs Docker only.

```sh
scripts/build.sh            # prints e.g. famedly/zitadel-patched:v4.20.3-1a2b3c4
scripts/build.sh prepare    # only the patched source, in .work/zitadel
```

The image is the official one with the binary replaced. It reports upstream's
version and has no migrations of its own, so switching between the two images
of the same release is safe in both directions.

## Tests

`tests/invite.sh <image>` clicks through an invitation with a real database and
mailbox: let the code expire or enter wrong ones, "Resend Code", activate with
the new code. The official image fails it.

CI runs it on both architectures, together with upstream's unit and integration
tests of the API. Only when all pass, `main` is published to
`registry.famedly.net/zitadel-patched/zitadel-patched`.

## Update Zitadel

Every Zitadel release, security fixes included, has to be built here first.

1. Set `tag` and `commit` in `UPSTREAM`.
2. Run `scripts/build.sh` and `tests/invite.sh`. If a patch does not apply, resolve it in
   `.work/zitadel` and finish with `git am --continue`.
3. Regenerate the patches:
   `git -C .work/zitadel format-patch --zero-commit --no-signature <commit>..HEAD -o "$PWD/patches"`

## License

AGPL-3.0, like Zitadel. `UPSTREAM` and `patches/` are the complete source of
the image.
