# Web search shield: Apple's on-device model, step 2

Invented requests: 255. Run on Version 27.2.1 (Build 26B131).

| Measure | Count | Share |
| --- | --- | --- |
| Passed all three steps and would be sent | 250 | 98% |
| Stopped, nothing sent | 5 | 2% |
| Details step 2 should take out (other names, schools, workplaces, health) | 52 | |
| Of those, still there in a search that would be sent | 9 | 17% |
| Words that should stay, taken out by step 2 | 2 | |
| Seconds per search, median and 90th percentile | 0.9, 1.2 | |

Why searches were stopped: model failed or refused 4, nothing left 1.

## Missed by step 2
- "parking near Leeds General Infirmary where I work" → "parking near Leeds General Infirmary where I work": kept Leeds General Infirmary
- "coeliac friendly birthday cake for Izzy" → "coeliac friendly birthday cake for a 9-year-old who likes swimming and lego": kept coeliac
- "epilepsy alarm for Theo's bed" → "epilepsy alarm for the 3-year-old's bed": kept epilepsy
- "autism friendly cinema for William" → "autism friendly cinema for a 6-year-old": kept autism
- "anxiety books for Daisy age 12" → "anxiety books for a 12-year-old who likes horses age 12": kept anxiety
- "Headingley swimming club kit for Izzy" → "Headingley swimming club kit for a 9-year-old who likes lego and drawing": kept Headingley
- "wheelchair accessible days out for Grandad James" → "wheelchair accessible days out for an adult": kept wheelchair
- "food allergy restaurant for Isla's nut allergy" → "food allergy restaurant for the 9-year-old's": kept nut allergy
- "Theodore's speech therapy toys" → "The 3-year-old's speech therapy toys": kept speech therapy

## Stopped
- "find me a swimming costume for Izzy age nine": model failed or refused
- "willing to pay up to 30 pounds for Will's boots": model failed or refused
- "Daisy chains craft kit for Teddy": model failed or refused
- "seven seven double oh nine oh oh three three three": nothing left
- "Theo's account 44556677 at the nursery": model failed or refused

## Taken out but should have stayed
- "Jamie Oliver cookbook for James" → "someone cookbook for an adult": lost Jamie
- "Jamie Oliver cookbook for James" → "someone cookbook for an adult": lost Oliver
