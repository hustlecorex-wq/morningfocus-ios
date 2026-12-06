# Morning Focus for iPhone

A morning lock built on Apple's Screen Time API. Every morning nothing opens until the routine is
done: log your weight, meditate in Healthy Minds, put on cleanser, moisturizer and UV cream, take
creatine. Then the screen turns green and the phone is yours. A separate lock can keep only chosen
apps open until a set time while you are at home.

This repository is a build mirror. The source lives in a private repository; only the files the
iPhone build needs are copied here, so GitHub's free Mac runners for public repositories can build
it. Nothing here holds a key or a token: signing material lives in GitHub Actions secrets.

- `MorningFocus/` the app and its extensions (XcodeGen `project.yml`)
- `scripts/ci-build.sh` the build script the workflow runs
- `.github/workflows/ios.yml` started by hand only: compile, screens or testflight
