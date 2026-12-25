# Deciding whether a question needs the web

Invented questions: 152, 128 with one right answer. Run on Version 27.2.1 (Build 26B131).

| Route | Right | Searched when it shouldn't | Didn't search when it should | Asked "Shall I search the web?" |
| --- | --- | --- | --- | --- |
| Phrases alone | 110 | 0 | 32 | 10 (1 needlessly) |
| Phrases, then Apple's on-device model | 151 | 0 | 1 | 0 (0 needlessly) |

The phrases settled 44 questions and the model decided 108. The model failed on 1 and the phrases decided those. Median 0.5 seconds a question.

## Fair either way: what the model chose
- "how do I make pancakes": device
- "give me ideas for a rainy day indoors": device
- "is that a good price": web
- "should I get the cheaper one": web
- "what about the weekend": followup
- "wellies": web
- "air fryer": device
- "present for a nine year old who likes swimming": device
- "something for Rose's birthday": device
- "ideas for Teddy's stocking": device
- "Lego": device
- "what should I get Daisy for Christmas": device
- "soft play": web
- "I need new school shoes for Will": web
- "we've run out of Calpol": web
- "Isla wants a mermaid swimsuit": web
- "the printer's out of ink": device
- "find me something to do on Sunday": web
- "is it worth getting a slow cooker": web
- "what's a good board game for a family of five": device
- "how do I get a red wine stain out of the carpet": device
- "is it safe to give Calpol and Nurofen together": device
- "what's the dose of Calpol for a six year old": web
- "how do I reset the boiler": web

## Wrong with the model
- "what's the latest on the Lego advent calendar sale": didn't search, should have

## Wrong with the phrases alone
- "is Argos open on Boxing Day": didn't search, should have
- "what time does the tip close today": didn't search, should have
- "best rated car seat for a three year old": didn't search, should have
- "is the Ninja Creami worth it": didn't search, should have
- "where's the nearest place to get a bike repaired": didn't search, should have
- "what's showing at the cinema this weekend": didn't search, should have
- "are there any pantomimes in Leeds this Christmas": didn't search, should have
- "new Paw Patrol toys for Christmas": didn't search, should have
- "which supermarket has the cheapest nappies": didn't search, should have
- "what are the bin collection changes over Christmas in Leeds": didn't search, should have
- "is the M62 closed today": didn't search, should have
- "train times Leeds to York on Saturday": didn't search, should have
- "when do the January sales start at Next": didn't search, should have
- "waterproof trousers for a six year old": didn't search, should have
- "what's the latest on the Lego advent calendar sale": didn't search, should have
- "recommended kids' scooters for age five": didn't search, should have
- "what are good family days out near Harrogate": didn't search, should have
- "does Aldi sell sledges this year": didn't search, should have
- "latest news on the rail strikes": didn't search, should have
- "when does the new Frozen film come out": didn't search, should have
- "look for a second hand bike for Isla": didn't search, should have
- "gluten free birthday cakes Leeds": didn't search, should have
- "swimming lessons for toddlers near me": didn't search, should have
- "what does a Lego Friends set cost": didn't search, should have
- "what time does Asda close on Christmas Eve": didn't search, should have
- "find a plumber in Headingley": didn't search, should have
- "ice skating sessions in York": didn't search, should have
- "what's on at the Royal Armouries this half term": didn't search, should have
- "anything closer to Leeds" (after "family days out near Harrogate"): didn't search, should have
- "how much would that be for two" (after "family railcard cost"): didn't search, should have
- "what time do they open" (after "Currys Leeds"): didn't search, should have
- "birthday party venues": didn't search, should have
