# agentic-factorio-lab

> **Designed with an AI agent, built by an AI agent.**
> A human owns the requirements, decisions and reviews; a Claude Code agent owns the specs, tests, implementation, verification and pull requests.

An in-game mod that helps you build a megabase in Factorio Space Age and earn all 88 achievements (59 base + 29 Space Age).
The mod generates train city block blueprints that match your progress (unlocked technologies) and guides placement on all five planets (Nauvis, Vulcanus, Fulgora, Gleba, Aquilo).

## Demo

Coming soon. A recording of the game screen will go here once the first working version is ready.

## Development flow

```mermaid
flowchart LR
  H[Human<br/>requirements, decisions, review] -->|issue| S
  subgraph A[Claude Code agent]
    direction LR
    S[Spec<br/>/adk:spec] --> T[Tests first<br/>/adk:tdd]
    T --> V[Verify against spec<br/>/adk:verify]
    V --> P[PR<br/>/adk:ship]
  end
  P --> R[GitHub<br/>CI + Claude review]
  R -->|fix findings| T
  R -->|decision needed| H
  R -->|pass| M[main]
```

- Every feature starts from a spec (requirement IDs, Given-When-Then, TC numbers), and test names link back to the spec through their TC numbers.
- A spec with any unresolved item (`[확인필요]`, "needs confirmation") is not implemented.
- Local runs and CI run the same verification command, and hooks check the verification and review results right before each commit and merge.

## Following the record

The specs, agent rules, issues and pull requests are written in Korean.

| What | Where |
| --- | --- |
| What is being built and why | [Spec index](docs/specification.md) |
| Spec writing rules | [docs/rules_spec.md](docs/rules_spec.md) |
| Rules the agent follows | [CLAUDE.md](CLAUDE.md) |
| Work items and decisions | [Issues](../../issues?q=is%3Aissue) |
| Changes, reviews and verification | [Pull requests](../../pulls?q=is%3Apr) |

## Tech stack

- Factorio 2.1 mod (Lua 5.2), targeting game version 2.1.25 + Space Age
- Tests: luaunit + Lua 5.2 (unit tests outside the game); lint: luacheck
- Development process: the `adk` plugin from [agentic-dev-kit](https://github.com/hwanyu365/agentic-dev-kit) (Spec-Driven + TDD)

## License

[MIT](LICENSE)
