# Contributing

Pull requests are welcome.

## How a change gets in and comes out

This repository is a copy, published with each version: one commit per version. The work happens in a private repository.

1. Open a pull request here.
2. If it is approved, it is brought into the private repository. It is never merged on GitHub.
3. It comes out in the next version, with credit to you as its author. Then the pull request is closed.

## Building and testing

Follow [Building from source](README.md#building-from-source) in the README. It needs no Apple developer account. Run the tests before you open a pull request, and add a test for new behavior.

## Interface texts

Every text of the interface exists in both languages, Portuguese and English, in `Sources/Interface/Strings.swift`. A change that adds or edits a text does it in both.

The microphone permission message is the exception: it is in `Sources/Resources/en.lproj` and `Sources/Resources/pt-BR.lproj`.

## Rights

Every pull request carries this statement:

> By opening this pull request, I confirm that this change is mine or that I have the right to submit it, I license it under the GPLv3, and I authorize Tyna Tech LLC to use and distribute it under other licenses too.
