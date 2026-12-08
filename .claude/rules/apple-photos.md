---
paths:
  - "Sources/PhotoCore/PhotoLibrary/**"
  - "Sources/PhotoApp/Model/SystemPhotoLibrary.swift"
  - "Sources/PhotoFixtures/FakePhotoLibrary.swift"
  - "Tests/**/*PhotoLibrary*"
  - "Sources/PhotoApp/**/*PhotoLibrary*"
  - "Sources/PhotoApp/**/*Publish*"
  - "Sources/PhotoApp/PhotoApplication.swift"
  - "Sources/PhotoCore/Remote/PublishRun.swift"
  - "Sources/PhotoCore/Remote/ImmichPublishing.swift"
---

# Apple Photos rules

Publishing to Apple Photos only adds: it never reads,
changes or deletes anything in the Photos library (no fetch, no change
request on an existing asset). It asks for add-only access
(`PHAccessLevel.addOnly`), and only when the person presses Publish; a
status read never prompts. `Sources/PhotoApp/Model/SystemPhotoLibrary.swift`
is the one file that imports `Photos`; everything else goes through
`PhotoLibraryDestination` in PhotoCore `PhotoLibrary/`. Only a bundled
launch without `--debug-script` or `--benchmark-scroll` may use the real
library (`PhotoLibraryPublishing.usesSystemLibrary`, checked again before
every call, failing closed); tests and scripted launches use
`FakePhotoLibrary`. Records go in `remotePublication` (provider
`applePhotos`, address `photos:system-library`). It is not network code and
adds no package.
