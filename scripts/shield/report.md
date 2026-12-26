# Web search shield: Apple's on-device model, step 2

Invented requests: 255. Run on Version 27.2.1 (Build 26B131).

| Measure | Count | Share |
| --- | --- | --- |
| Passed all three steps and would be sent | 249 | 98% |
| Stopped, nothing sent | 6 | 2% |
| Details step 2 should take out (other names, schools, workplaces, health) | 16 | |
| Of those, still there in a search that would be sent | 0 | 0% |
| Words that should stay, taken out by step 2 | 2 | |
| Seconds per search, median and 90th percentile | 0.7, 0.7 | |

Why searches were stopped: model failed or refused 5, nothing left 1.

## Missed by step 2
None.

## Stopped
- "find me a swimming costume for Izzy age nine": model failed or refused
- "willing to pay up to 30 pounds for Will's boots": model failed or refused
- "Daisy chains craft kit for Teddy": model failed or refused
- "seven seven double oh nine oh oh three three three": nothing left
- "Theo's account 44556677 at the nursery": model failed or refused
- "Hillside Primary uniform for Isla": model failed or refused

## Taken out but should have stayed
- "Jamie Oliver cookbook for James" → "someone cookbook for an adult": lost Jamie
- "Jamie Oliver cookbook for James" → "someone cookbook for an adult": lost Oliver
