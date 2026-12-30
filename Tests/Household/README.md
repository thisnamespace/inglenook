# The test household

An invented family for trying new builds on: Sam, Ella and Percy. Nothing here is anyone's (rule 7).

- `Statements/`: a joint account and a card, November and December 2026. `HouseholdTests` holds what they add up to. The `.txt` is the PDF's text, for Linux, which has no PDFKit.
- `More statements/`: a second card, October to December 2026, for what comes round: Apple at two prices, a gym, music that went up, a fee and a lot of coffee. Not put on the simulators, so the months above still add up: open them by hand. `SavingsTests` reads them.
- `Vaults/`: the family's vault as each build wrote it, in plain JSON. `HouseholdTests` opens every one in the code as it is now and fails if anything in it was lost.

`scripts/test-household.sh` puts the family on a simulator, updates the app over it, and saves its vault here. Save one for each build that goes on a phone, named by its date and commit, and never change or delete an old one: a phone may still hold a vault that old.

When a change is meant to drop something, name it in `HouseholdTests.meantToGo` and say why.
