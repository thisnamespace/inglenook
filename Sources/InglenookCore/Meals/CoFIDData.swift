// Generated from McCance and Widdowson's Composition of Foods Integrated Dataset (CoFID), 2021,
// published by Public Health England on GOV.UK. Contains public sector information licensed under
// the Open Government Licence v3.0. Do not edit by hand.
//
// One food a line, tab separated, each figure for 100 g of the edible part:
// code, name, group, edible proportion, energy (kcal), protein (g), fat (g), carbohydrate (g),
// total sugars (g), fibre AOAC (g), saturated fat (g), n-3 fat (g), sodium (mg), calcium (mg),
// iron (mg), iodine (µg), vitamin A as retinol equivalent (µg), vitamin D (µg), vitamin B12 (µg),
// folate (µg), vitamin C (mg). An empty figure is one the tables don't give; a trace is 0.

enum CoFIDData {
    static let table = #"""
13-145	Ackee, canned, drained	DG		151	2.9	15.2	0.8	0.8			0.07	240	35	0.7	0		0	0	41	30
13-146	Agar, dried	DG	1	16	1.3	1.2	0	0		0.3		110	760	20.6		0	0	0	0	0
13-147	Agar, dried, soaked and drained	DG	1	2	0.2	0.1	0	0		0		10	110	3.5		0	0	0	0	0
13-148	Alfalfa sprouts, raw	DG	1	24	4	0.7	0.4	0.3				6	32	1		16	0	0	36	2
13-801	Allspice, ground	H	1		6.1	8.7				2.5		77	660	7.1		54	0	0	0	0
14-870	Almonds, flaked and ground	GA	1	612	21.1	55.8	6.9	4.2		4.43	0.27	14	240	3	2	0	0	0	48	0
14-897	Almonds, toasted	GA	1	579	21	52.5	5.9	5.1	10.9	4.09		3	268	3.73	2	0	0	0	55	0
14-898	Almonds, weighed with shells	GA	0.37	205	7.8	18.5	1.9	1.6	4.6	1.41		0	100	1.37	1	0	0	0	16	0
14-896	Almonds, whole kernels	GA	1	554	21.2	49.9	5.3	4.5	12.5	3.8		1	269	3.71	2	0	0	0	44	0
13-150	Amaranth leaves, boiled in unsalted water	DG	1	16	3	0.3	0.3	0.2		0.1		11	220	2.4		245	0	0	51	31
13-149	Amaranth leaves, raw	DG	0.89	18	3.5	0.3	0.3	0.2		0.1		13	270	3		285	0	0	85	42
14-001	Amla	FA	0.89	58	0.5	0.1	13.7			0		5	50	1.2		1	0	0		
16-448	Anchovies, canned in oil, drained	JC	0.74	191	25.2	10	0	0	0	1.6		5870	300	4.1		57		11	18	0
13-802	Anise seeds	H	1		17.6	15.9				2.3		16	650	37		0	0	0	0	0
14-272	Apple juice concentrate, unsweetened, commerical	PE	1	223	0.5	0.6	57.6	57.6		0.1		11	35	1.6	0	0	0	0	1	49
14-331	Apple juice, clear, ambient and chilled	FC	1	37	0.1	0	9.7	9.7	0	0		3	6	0.06	0	0	0	0	1	26
17-851	Apple sauce, homemade	WC	1	79	0.3	0.2	20.2	20.2	1.4	0.05		2	5	0.11	3	0	0	0	1	9
14-344	Apples, cooking, baked with sugar, flesh only	FA	1	69	0.2	0.4	17.1	17.1	1.9	0.07		1	5	0.17	4	0	0	0	0	14
14-345	Apples, cooking, baked with sugar, flesh only, weighed with skin	FA	0.84	57	0.2	0.3	14.3	14.3	1.6	0.06		1	4	0.14	3	0	0	0	0	12
14-342	Apples, cooking, baked without sugar, flesh only	FA	1	47	0.2	0.4	11.4	11.4	2	0.07		1	3	0.12	4	0	0	0	0	15
14-343	Apples, cooking, baked without sugar, flesh only, weighed with skin	FA	0.84	40	0.2	0.3	9.6	9.6	1.7	0.06		1	3	0.1	3	0	0	0	0	13
14-362	Apples, cooking, raw, flesh only, peeled	F	1	37	0.3	0.3	8.9	8.9	1.7	0.06		2	4	0.1	4	0	0	0	5	14
14-363	Apples, cooking, raw, flesh only, weighed with skin and core	F	0.73	27	0.2	0.2	6.5	6.4	1.2	0.04		1	3	0.07	3	0	0	0	0	10
14-332	Apples, cooking, stewed with sugar, flesh only	FA	1	81	0.2	0.3	20.8	20.8	1.4	0.06		1	3	0.1	4	0	0	0	0	11
14-320	Apples, cooking, stewed without sugar, flesh only	FA	1	40	0.2	0.3	9.7	9.7	1.7	0.06		1	3	0.1	4	0	0	0	0	12
14-016	Apples, eating, dried	FA	1	238	2	0.5	60.1	60.1		0.1		16	16	0.5	0	15	0	0	0	0
14-319	Apples, eating, raw, flesh and skin	FA	1	51	0.6	0.5	11.6	11.6	1.2	0.12		1	5	0.09	4	2	0	0	0	6
14-346	Apples, eating, raw, flesh and skin, weighed with core	FA	0.87	43	0.5	0.4	10	10	1	0.1		1	5	0.08	4	2	0	0	0	5
14-031	Apricots, dried	FA	1	188	4.8	0.7	43.4	43.4				56	92	4.1		105	0	0	14	0
14-032	Apricots, dried, stewed with sugar	FA	1	92	1.9	0.3	22	22		0		21	36	1.6		43	0	0	1	0
14-033	Apricots, dried, stewed without sugar	FA	1	77	2	0.3	17.8	17.8		0		22	37	1.7		44	0	0	1	0
14-025	Apricots, raw, flesh and skin	FA	1	31	0.9	0.1	7.2	7.2		0		2	15	0.5		67	0	0	5	6
14-026	Apricots, raw, flesh and skin, weighed with stones	FA	0.92	29	0.8	0.1	6.6	6.6		0		2	14	0.5		63	0	0	5	5
14-392	Apricots, ready-to-eat, semi-dried	FA	1	161	2.2	0.5	39.4	39.4	5.3	0.13	0.12	9	71	1.35	18	92	0	0	13	1
14-027	Apricots, stewed with sugar	FA	1	72	0.7	0.1	18.3	18.3		0		1	12	0.8		17	0	0	0	4
14-028	Apricots, stewed with sugar, weighed with stones	FA	0.93	67	0.6	0.1	17.1	17.1		0		1	11	0.7		16	0	0	0	4
14-029	Apricots, stewed without sugar	FA	1	27	0.7	0.1	6.2	6.2		0		1	13	0.8		18	0	0	1	4
14-030	Apricots, stewed without sugar, weighed with stones	FA	0.93	25	0.7	0.1	5.8	5.8		0		1	12	0.7		17	0	0	1	4
13-152	Arrowhead, boiled in unsalted water	DG	1	91	4.2	0.3	17.8					18	11	2.2		0	0	0		1
13-151	Arrowhead, raw	DG	0.81	107	5	0.3	21.5					22	13	2.6		0	0	0		5
11-001	Arrowroot	AA	1	355	0.4	0.1	94	0				5	7	2		0	0	0	0	0
13-155	Artichoke, globe, base of leaves and heart, boiled in unsalted water	DG	1	18	2.9	0.2	2.7	1.3		0.1		15	44	0.5		15	0	0	50	1
13-154	Artichoke, globe, boiled, weighed as served	DG	0.43	8	1.2	0.1	1.2	0.6		0		6	19	0.2		6	0	0	21	0
13-153	Artichoke, globe, raw	DG	0.43	18	2.8	0.2	2.7	1.3		0.1		27	41	0.7		15	0	0	68	2
13-156	Artichoke, Jerusalem, boiled in unsalted water, flesh only	DG	1	41	1.6	0.1	10.6	1.6		0		3	30	0.4		3	0	0		2
13-803	Asafoetida	H	1		4	1.1							690	22.2		1	0	0		0
13-639	Asparagus, grilled	DG	1	25.1	3.5	0.4	2	2	1.6	0.06		3	27	0.6	0	39	0	0	122	10
13-157	Asparagus, raw	DG	0.75	25	2.9	0.6	2	1.9		0.1		1	27	0.7	0	53	0	0	175	12
13-640	Asparagus, roasted in rapeseed oil	DG	1	35	3.5	1.5	2	2	1.6	0.12		4	28	0.6	0	39	0	0	123	10
13-638	Asparagus, steamed	DG	1	21	2.9	0.4	1.6	1.6	1.3	0.05		3	23	0.5	0	32	0	0	102	8
13-651	Aubergine, flesh and skin, boiled in unsalted water	DG	1	14	0.7	0.5	1.8	1.6	1.8	0.13		1	8	0.17	1	6	0	0	7	1
13-412	Aubergine, fried in butter	DG	1	302	1.2	31.9	2.8	2.6		21.1		2	8	0.5	1	21	0	0	5	1
13-162	Aubergine, fried in corn oil	DG	1	302	1.2	31.9	2.8	2.6		4.1		2	8	0.5	1	21	0	0	5	1
13-577	Aubergine, fried in rapeseed oil	DG	1	302	1.2	31.9	2.8	2.6		2.18		2	8	0.5	1	21	0	0	5	1
13-161	Aubergine, raw	DG	0.96	15	0.9	0.4	2.2	2		0.1		2	10	0.3	1	12	0	0	18	4
15-001	Aubergine, stuffed with lentils and vegetables	DR	1	64	2	4.6	3.9	1.7		0.5		79	12	0.8		21	0	0	10	3
15-662	Aubergine, stuffed with rice	DR	1	86	1.9	2.1	15.9	6		0.22		7	21	0.58	1	24	0	0	12	5
15-663	Aubergine, stuffed with vegetables, cheese topping	DR	1	119	5	9.7	3.6	3.2		3.48		109	125	0.6	6	98	0	0.3	34	7
14-039	Avocado, Fuerte, flesh only	FA	1	189	2.1	19.3	1.9	0.5		3.5		9	11	0.4	2	3	0	0	13	5
14-040	Avocado, Fuerte, flesh only, weighed with skin and stone	FA	0.71	134	1.5	13.7	1.3	0.4		2.5		6	8	0.3	1	2	0	0	9	3
14-386	Avocado, Hass, flesh only	FA	1	171	1.8	17.4	1.8	0.4	3.1	4.15		7	19	0.51	1	3	0	0	31	1
14-387	Avocado, Hass, flesh only, weighed with skin and stone	FA	0.69	118	1.3	12	1.3	0.3	2.1	2.86		5	13	0.35	0	2	0	0	21.6	0.8
16-001	Ayr, raw	JA		75	15.9	1.3	0	0					380	0.7		0	0			0
14-043	Babaco, flesh only	FA	0.98	17	1.1	0.1	3.1	3.1		0		2	11	0.4		29	0	0		26
16-169	Bacha, raw	JC		123	18.1	5.6	0	0					520	0.7						0
19-644	Bacon loin steaks, lean, grilled	MAA	1	158	28.9	4.3	1.1	1.1		1.55		990	6	0.6	8	0	0.3	1	3	0
19-660	Bacon rashers, back, 'tendersweet', grilled	MAA	1	213	26.4	11.9	0	0	0	4.5		1390	8	0.8	7	0	0.6	1	3	0
19-645	Bacon rashers, back, dry-cured, grilled	MAA	1	257	28.4	15.9	0	0	0	6		1730	9	0.8	9	0	0.8	1	3	0
19-498	Bacon rashers, back, dry-fried	MAA	1	295	24.2	22	0	0	0	8.3		1410	6	0.6	7	0	0.6	1	2	0
19-499	Bacon rashers, back, fat trimmed, grilled	MAA	1	214	25.7	12.3	0	0	0	4.6		1430	8	0.7	8	0	0.7	1	3	0
19-646	Bacon rashers, back, fat trimmed, raw	MAA	1	136	18.8	6.7	0	0	0	2.5		1000	6	0.5	6	0	0.5	1	2	0
19-500	Bacon rashers, back, grilled	MAA	1	287	23.2	21.6	0	0	0	8.1	0.31	1390	7	0.6	7	0	0.6	1	5	0
19-501	Bacon rashers, back, grilled crispy	MAA	1	313	36	18.8	0	0	0	7.1		2000	10	1.1	11	0	1	1	4	0
19-502	Bacon rashers, back, microwaved	MAA	1	307	24.2	23.3	0	0	0	8.8		1730	8	0.7	7	0	0.6	1	2	0
19-497	Bacon rashers, back, raw	MAA	0.97	215	16.5	16.5	0	0	0	6.2	0.24	1140	5	0.4	5	0	0.3	0	3	1
19-009	Bacon rashers, back, reduced salt, grilled	MAA	1	282	24.1	20.6	0	0	0	7.8		1130	7	0.7	7	0	0.6	1	2	0
19-659	Bacon rashers, back, smoked, grilled	MAA	1	293	23.4	22.1	0	0	0	8.3		1390	7	0.7	7	0	0.6	1	2	0
19-647	Bacon rashers, back, sweetcure, grilled	MAA	1	258	23.8	17.4	1.6	1.6	0	6.6		1390	7	0.8	7	0	0.6	1	3	0
19-648	Bacon rashers, middle, fried in corn oil	MAA	1	350	23.4	28.5	0	0	0	9.8	0.53	1390	10	0.7	7	0	0.6	1	6	0
19-503	Bacon rashers, middle, grilled	MAA	1	307	24.8	23.1	0	0	0	8.4	0.38	1390	8	0.7	8	0	0.6	1	3	0
19-649	Bacon rashers, middle, raw	MAA	0.92	241	15.2	20	0	0	0	7.3	0.26	1050	6	0.4	6	0	0.5	1	5	0
19-504	Bacon rashers, streaky, fried in corn oil	MAA	1	335	23.8	26.6	0	0	0	9.1		1680	7	0.7	7	0	0.6	1	1	0
19-018	Bacon rashers, streaky, grilled	MAA	1	337	23.8	26.9	0	0	0	9.8	0.39	1680	9	0.8	6	0	0.7	1	3	0
19-016	Bacon rashers, streaky, raw	MAA	0.91	276	15.8	23.6	0	0		8.2	0.37	1260	6	0.5	7	0	0.9	1	3	0
19-537	Bacon, fat only, average, cooked	MAA	1	692	9.3	72.8	0	0	0	28.5		740	7	0.8	11	0		0	0	0
19-650	Bacon, fat only, average, raw	MAA	1	747	4.8	80.9	0	0	0	31.5		420	3	0.7	11	0	0	0	0	0
11-970	Bagels, plain	AP	1	273	10	1.8	57.8	4.8	3			400				0	0	0		0
13-578	Baked beans, canned in barbecue sauce	DB	1	77	5.3	0.4	14	4.8	4.9			260					0	0		0
13-532	Baked beans, canned in tomato sauce	DB	1	81	5	0.5	15	4.8	4.9	0.09	0.15	261	42	1.42	0	4	0	0	29	0
13-535	Baked beans, canned in tomato sauce, reduced sugar, reduced salt	DB	1	75	5	0.5	13.5	3.3	4.9	0.09		190	42	1.42	0	4	0	0	29	0
13-579	Baked beans, canned in tomato sauce, with pork sausages	DB	1	98	6	4.5	11	4	3.3			260	39	1.5		9	0		16	0
12-500	Baking fat and margarine (75-90% fat), hard block	BTM	1	688	0	76.4	0	0	0	26.41	2.96	600	1	0.08	0	905	8.8	0	0	0
17-355	Baking powder	WY	1	163	5.2	0	37.8	0	0	0		11800	1130	0	0	0	0	0	0	0
11-1029	Banana bread, homemade	AN	1	331	4.4	12.4	53.9	36.3		3.27		171	85	1.1				0.2	11	2
12-556	Banana split, homemade	BP	1	205	2.3	11.8	23.9	18.4	0.6	6.91		38	48	0.36	16	119	0	0.4	12	4
14-318	Bananas, flesh only	FA	1	81	1.2	0.1	20.3	18.1	1.4	0.04		0	6	0.27	3	4	0	0	14	9
14-347	Bananas, raw, flesh only, weighed with skin	FA	0.63	51	0.8	0	12.8	11.4	0.9	0.03		0	4	0.17	2	3	0	0	9	5
11-1030	Bannocks, made with beremeal, homemade	AF	1	266	9.3	1.7	56.8	3.1	1	0.23		111	107	3.65		3	0	0	17	0
11-951	Bannocks, made with wheat flour, homemade	AF	1	292	8.5	1.3	65.5	2.4	3.1	0.46		152	134	1.52		3	0	0	8	0
17-705	Barbecue sauce	WCN	1	140	1	0.1	36.1	29.9	1.2	0		630	17	0.6	1	84	0	0	5	3
17-769	Barbecue sauce, homemade	WC	1	300	2.7	21	26.1	21.5	1.7	12.45		392	74	2.28		260	0.2	0.1	5	2
14-804	Barcelona nuts, Kernel only	GA	1	639	10.9	64	5.2	3.4				3	170	3		0	0	0		0
14-805	Barcelona nuts, kernel only, weighed with shells	GA	0.62	397	6.8	39.7	3.2	2.1				2	110	1.9		0	0	0		0
17-844	Barley water, diluted	PCC	1	18	0.1	0	4.7	4.3	0	0		3	1	0	0	21	0	0	1	2
17-743	Barley water, undiluted	PCC	1	90	0.3	0	23.7	21.5	0	0		15	5	0	0	105	0	0	5	10
11-003	Barley, pearl, boiled	AA	1	120	2.7	0.6	27.6	0				1	7	1		0	0	0	3	0
11-002	Barley, pearl, raw	AA	1	360	7.9	1.7	83.6	0			0.07	3	20	3		0	0	0	20	0
13-805	Basil, dried, ground	H	1	251	14.4	4	43.2					34	2110	42		940	0	0	0	0
13-804	Basil, fresh	H	1	40	3.1	0.8	5.1					9	250	5.5		660	0	0		26
16-386	Bass, sea, flesh only, baked	JA	0.88	154	23.2	6.8	0	0	0	1.47	1.23	80	31	0.27	10	24	0	2.9	4	0
16-463	Bass, sea, flesh only, baked, weighed with bones and skin	JA	0.89	137	20.6	6.1	0	0	0	1.31	1.1	71	28	0.24	9	21	0	2.6	4	0
16-385	Bass, sea, flesh only, raw	JA	0.63	168	20	9.8	0	0	0	2.16	1.71	72	14	0.27	8	34	0	3	5	0
16-464	Bass, sea, flesh only, raw, weighed with bones and skin	JA	0.86	144	17.2	8.4	0	0	0	1.86	1.47	62	12	0.23	7	29	0	2.6	4	0
13-806	Bay leaf, dried	H	1	313	7.6	8.4	48.6			2.3		23	830	43		620	0	0	0	0
15-664	Bean loaf, mixed beans, homemade	DR	1	148	6.6	7.2	15.1	3.6		0.59		5	42	1.61		26	0	0	52	4
15-665	Beanburger, aduki, fried in rapeseed oil, homemade	DR	1	190	8.1	7.3	24.1	2.3				208	46	2.1		28	0.3	0.2		4
15-666	Beanburger, butter bean, fried in rapeseed oil, homemade	DR	1	194	5.7	10.6	20.2	3		0.85		71	32	1.72		346	0	2.2	387	1
15-667	Beanburger, red kidney bean, fried in rapeseed oil	DR	1	202	6.2	10.7	21.7	2.6		0.85		71	61	1.98		346	0	0.3	57	1
15-668	Beanburger, soya, fried in rapeseed oil	DR	1	193	10.5	10.7	14.5	3.7		1.18		201	67	2.55		40	0.3	0.2	39	5
13-042	Beans, aduki, whole, dried, boiled in unsalted water	DB	1	123	9.3	0.2	22.5	0.5				2	39	1.9		1	0	0		0
13-041	Beans, aduki, whole, dried, raw	DB	1	272	19.9	0.5	50.1	1				5	84	4.2		2	0	0		0
13-049	Beans, balor, ends trimmed, raw	DB	0.88	23	2.7	0.1	3	2.4		0		1	58	1.2			0	0		
13-063	Beans, blackeye, whole, dried, boiled in unsalted water	DB	1	116	8.8	0.7	19.9	1.1		0.2		5	21	1.9		2	0	0	210	0
13-062	Beans, blackeye, whole, dried, raw	DB	1	311	23.5	1.6	54.1	2.9		0.5		16	81	7.6		6	0	0	630	1
13-067	Beans, broad, dried, raw	DB	1	245	26.1	2.1	32.5	5.9		0.3		11	100	5.5			0	0		0
13-648	Beans, broad, whole, boiled in unsalted water	DB	1	91	9	1	12.3	1.1	9	0.13		2	35	1.82	4	16	0	0	66	2
13-064	Beans, broad, whole, raw	DB	0.23	59	5.7	1	7.2	1.3		0.1		1	23	0.9	4	28	0	0	145	32
13-559	Beans, butter, canned, re-heated, drained	DB	0.57	77	5.9	0.5	13	1.1		0.1		0	15	1.5		0	0	0	12	0
13-663	Beans, butter, dried, boiled in unsalted water	DB	1	105	8.1	1.1	16.8	1.4	11.2	0.18		0	31	1.93	1	0	0	0		0
13-070	Beans, butter, dried, raw	DB	1	290	19.1	1.7	52.9	3.6		0.4		40	85	5.9		0	0	0		0
13-666	Beans, cannellini, canned, re-heated, drained	DB	0.66	104	7.6	1.6	15.9	0.7	6.8	0.27		7	93	1.9	1		0	0	8	0
13-670	Beans, chick peas, canned, re-heated, drained	DB	0.62	129	8.4	3	18.3	0.7	7.1	0.29		1	48	1.9	1	4	0	0	35	0
13-077	Beans, chick peas, Kabuli, split, dried, boiled in unsalted water	DB	1	114	7.7	2	17.4	1		0.2		5	12	2.1		3	0	0	54	0
13-076	Beans, chick peas, Kabuli, split, dried, raw	DB	1	325	22.7	5.4	49.6	2.6		0.5		39	50	5.3		9	0	0	180	0
13-662	Beans, chick peas, Kabuli, whole, dried, boiled in unsalted water	DB	1	129	8.4	3	18.3	0.7	10.6	0.29		1	48	1.9	1	4	0	0	35	0
13-074	Beans, chick peas, Kabuli, whole, dried, raw	DB	1	320	21.3	5.4	49.6	2.6		0.5		39	160	5.5		10	0	0	180	0
13-080	Beans, cluster, raw	DB	0.86	23	2.6	0.1	3	2.9		0		1	150	2.5			0	0		
13-667	Beans, edamame, frozen, boiled in unsalted water	DB	0.51	142	12.2	7.6	6.5	2.6	5.9	0.85	0.42	5	88	2.73	2		0	0	15	11
13-515	Beans, green, boiled in unsalted water	DB	1	26	2.1	0.3	4	3	4.1	0.06		0	61	1.06	2	24	0	0	58	6
13-514	Beans, green, raw	DB	0.91	24	2.1	0.4	3.1	2.2	3.4	0.08		0	52	1.04	2	42	0	0	58	8
13-665	Beans, haricot, canned, re-heated, drained	DB	0.74	96	7.1	1	15.6	0.6	6.8	0.2		6	111	2.29	1	0	0	0		0
13-087	Beans, haricot, whole, dried, boiled in unsalted water	DB	1	95	6.6	0.5	17.2	0.8		0.1		15	65	2.5		0	0	0		0
13-086	Beans, haricot, whole, dried, raw	DB	1	286	21.4	1.6	49.7	2.8		0.3		43	180	6.7		0	0	0		0
13-099	Beans, mung, dahl, dried, boiled in unsalted water	DB	1	92	7.8	0.4	15.3	0.5		0.1		2	8	1.2		2	0	0	35	0
13-098	Beans, mung, dahl, dried, raw	DB	1	291	26.8	1.1	46.3	1.5		0.3		12	35	5.5		6	0	0	140	0
13-664	Beans, mung, whole, dried, boiled in unsalted water	DB	1	100	8.6	0.7	15.8	0.4	6.1	0.18		0	30	1.66	2	2	0	0	35	0
13-096	Beans, mung, whole, dried, raw	DB	1	279	23.9	1.1	46.3	1.5		0.3		12	89	6		4	0	0	140	0
13-100	Beans, papri, raw	DB	0.88	40	5.4	0.3	4.2	1.8				1	100	2.4			0	0		
13-105	Beans, pigeon peas, dahl, dried, boiled in unsalted water	DB	1	118	8.7	0.5	21.2	0.6		0.1		14	14	1		2	0	0	25	0
13-104	Beans, pigeon peas, dahl, dried, raw	DB	1	324	21.8	1.9	58.6	1.7		0.4		38	37	2.8		5	0	0	100	0
13-103	Beans, pigeon peas, whole, dried, boiled in unsalted water	DB	1	117	8.5	0.5	21.2	0.6		0.1		14	52	1.3		2	0	0	25	0
13-102	Beans, pigeon peas, whole, dried, raw	DB	1	317	20	1.9	58.6	1.7		0.4		38	140	3.4		5	0	0	100	0
13-107	Beans, pinto, dried, boiled in unsalted water	DB	1	137	8.9	0.7	23.9			0.1		1	47	2.3		0	0	0	145	2
13-106	Beans, pinto, dried, raw	DB	1	327	21.1	1.6	57.1			0.2		10	130	5.4		1	0	0	520	7
13-108	Beans, pinto, re-fried beans	DB	1	107	6.2	1.1	15.3					420	46	1.8			0	0		6
13-660	Beans, red kidney, canned in water, re-heated, drained	DB	0.66	100	8.6	1	15.1	0.8	6.8	0.2		0	38	2.26	5	1	0	0	45	0
13-659	Beans, red kidney, dried, boiled in unsalted water	DB	1	100	8.6	1	15.1	0.8	11.1	0.2		0	38	2.26	5	1	0	0	45	0
13-109	Beans, red kidney, dried, raw	DB	1	266	22.1	1.4	44.1	2.5		0.2		18	100	6.4		2	0	0	130	4
13-654	Beans, runner, boiled in unsalted water	DB	1	16	1.1	0.5	1.9	1.6	2.2	0.1		0	18	0.44	0	12	0	0	42	2
13-112	Beans, runner, raw	DB	0.86	22	1.6	0.4	3.2	2.8		0.1		0	33	1.2	2	24	0	0	60	18
13-116	Beans, soya, dried, boiled in unsalted water	DB	1	141	14	7.3	5.1	2.1		0.9		1	83	3	2	1	0	0	54	0
13-115	Beans, soya, dried, raw	DB	1	370	35.9	18.6	15.8	5.5		2.3		5	240	9.7	6	2	0	0	370	0
13-117	Beans, sword, raw	DB	0.98	41	2.5	0.3	7.2					29	60	2		4	0	0		12
13-580	Beansprouts, mung, boiled in unsalted water	DB	1	25	2.5	0.5	2.8	1.4		0.1		4	19	2.2		8	0	0	17	2
13-426	Beansprouts, mung, raw	DB	1	31	2.9	0.5	4	2.2		0.1		5	20	1.7		7	0	0	61	7
13-567	Beansprouts, mung, stir-fried in rapeseed oil	DB	1	72	1.9	6.1	2.5	1.4		0.47		3	12	1		4	0	0	43	7
19-471	Beef bourguignon, homemade	MR	1	140	13.8	6.2	2.5	0.9	0.4	2.09		238	13	1.6	8	3	0.4	0.9	6	1
19-548	Beef bourguignonne, made with lean beef, homemade	MR	1	105	14.1	4.2	2.5	0.8	0.5	1.25		233	13	1.65		3	0.5	0.9	7	1
17-514	Beef extract	WY	1	179	40.4	0.6	3.2	0.4	0			4370	37	8.1		0	0	8	1300	0
19-588	Beef olives, homemade	MR	1	159	13.9	11	1.6	0.3	0.2	4.07		437	9	1.06	6	1	0.3	0.8	6	0
19-589	Beef steak pudding, homemade	MR	1	207	11.5	10.2	18.7	0.8	1.1	5.41		82	31	1.1	10	5	0.2	0.7	13	0
19-551	Beef Stroganoff, homemade	MR	1	171	15.3	11.2	2.5	2.1	0.6	6.22		54	30	1.56		93	0.3	1.1	11	0
19-552	Beef Wellington, homemade	MR	1	356	16.3	25.5	16.2	0.7	1.4	10.19		297	41	2.41		1073	0.4	1.9	14	
18-009	Beef, braising steak, braised, lean and fat	MAC	1	246	32.9	12.7	0	0	0	5.3	0.07	60	8	2.6	15	1	0.7	3	52	0
18-008	Beef, braising steak, braised, lean only	MAC	1	225	34.4	9.7	0	0	0	4.1		62	8	2.7	15	1	0.8	3	54	0
18-006	Beef, braising steak, raw, lean	MAC	1	139	21.8	5.7	0	0		2.4		64	5	1.5	17	0	0.5	2	50	0
18-007	Beef, braising steak, raw, lean and fat	MAC	0.99	160	20.7	8.6	0	0		3.8		60	5	1.4	16	0	0.5	2	53	0
18-010	Beef, braising steak, slow cooked, lean	MAC	1	197	31.4	7.9	0	0		3.4		53	7	2.5	12	0	0.7	3	49	0
18-011	Beef, braising steak, slow cooked, lean and fat	MAC	1	217	29	11.2	0	0		4.8		50	7	2.3	12	0	0.5	2	45	0
18-014	Beef, brisket, boiled, lean	MAC	1	225	31.4	11	0	0		4.6	0.13	50	9	2.2	10	0	0.7	3	14	0
18-015	Beef, brisket, boiled, lean and fat	MAC	0.98	268	27.8	17.4	0	0		7.2		46	8	1.9	10	0	0.6	2	15	0
18-012	Beef, brisket, raw, lean	MAC	1	139	21.1	6.1	0	0		2.5		59	4	1.7	10	0	0.5	2	14	0
18-013	Beef, brisket, raw, lean and fat	MAC	0.99	218	18.4	16	0	0		6.7		50	4	1.5	9	0	0.4	2	14	0
18-005	Beef, fat, average, cooked	MAC	1	533	15.5	52.3	0	0	0	24.3		35	6	1	14	0	0	2	26	0
18-003	Beef, fat, average, raw	MAC	1	558	18.9	53.6	0	0	0	24.9		26	5	0.7	10	0	0	1	18	0
18-004	Beef, fat, average, raw, extra trimmed	MAC	1	677	6.8	72.2	0	0		33.4										0
18-018	Beef, fillet steak, fried in corn oil, lean	MAC	1	184	28.2	7.9	0	0		3.4		68	6	2.3	10	0	0.6	2	16	0
18-019	Beef, fillet steak, fried in corn oil, lean and fat	MAC	1	192	28	8.9	0	0		3.9		67	6	2.3	10	0	0.6	2	17	0
18-022	Beef, fillet steak, from steakhouse, lean	MAC	1	178	28.7	7	0	0		3.2	0.11	61	5	3.6	11	0	0.7	2	8	0
18-023	Beef, fillet steak, from steakhouse, lean and fat	MAC	1	184	28.5	7.8	0	0		3.6		61	5	3.5	11	0	0.6	2	9	0
18-020	Beef, fillet steak, grilled, lean	MAC	1	188	29.1	8	0	0		3.6		70	6	2.3	11	0	0.7	2	17	0
18-021	Beef, fillet steak, grilled, lean and fat	MAC	1	200	28.7	9.5	0	0		4.4		67	6	2.3	11	0	0.6	2	17	0
18-016	Beef, fillet steak, raw, lean	MAC	1	140	21.2	6.1	0	0		2.8		44	4	2.1	7	0	0.5	2	10	0
18-017	Beef, fillet steak, raw, lean and fat	MAC	1	155	20.9	7.9	0	0		3.8		43	4	2	7	0	0.4	2	11	0
18-026	Beef, flank, pot-roasted, lean	MAC	1	253	31.8	14	0	0		5.7		51	7	2.1	10	0	0.7	3	16	0
18-027	Beef, flank, pot-roasted, lean and fat	MAC	0.98	309	27.1	22.3	0	0		9.1	0.19	45	7	1.8	10	0	0.5	2	17	0
18-024	Beef, flank, raw, lean	MAC	1	175	22.7	9.3	0	0		3.8		64	5	1.8	10	0	0.5	2	16	0
18-025	Beef, flank, raw, lean and fat	MAC	1	266	19.7	20.8	0	0		8.7		54	5	1.5	10	0	0.4	2	16	0
18-030	Beef, fore-rib/rib-roast, microwaved, lean	MAC	1	243	35	11.4	0	0		5		60	8	2.8	13	0	0.8	3	14	0
18-031	Beef, fore-rib/rib-roast, microwaved, lean and fat	MAC	1	306	30.4	20.5	0	0		9.2		54	7	2.4	13	0	0.6	3	16	0
18-032	Beef, fore-rib/rib-roast, microwaved, lean and fat, weighed with bone	MAC	0.83	254	25.2	17	0	0		7.7		45	6	2	11	0	0.5	2	13	0
18-028	Beef, fore-rib/rib-roast, raw, lean	MAC	1	145	21.5	6.5	0	0		2.9		61	5	1.7	10	0	0.5	2	15	0
18-029	Beef, fore-rib/rib-roast, raw, lean and fat	MAC	1	253	18.8	19.8	0	0		8.9		52	5	1.5	10	0	0.4	2	16	0
18-033	Beef, fore-rib/rib-roast, roasted, lean	MAC	1	236	33.3	11.4	0	0		5.1		57	9	2	12	0	0.8	3	18	0
18-034	Beef, fore-rib/rib-roast, roasted, lean and fat	MAC	1	300	29.1	20.4	0	0		9.2		54	8	1.8	12	0	0.6	3	19	0
18-035	Beef, fore-rib/rib-roast, roasted, lean and fat, weighed with bone	MAC	0.84	252	24.4	17.1	0	0		7.7		43	7	1.5	10	0	0.5	2	16	0
18-468	Beef, lean, average, raw	MAC	1	129	22.5	4.3	0	0	0	1.74	0.07	63	5	2.7	10	0	0.5	2	19	0
18-002	Beef, lean, average, raw, extra trimmed	MAC	1	132	21.6	5.1	0	0		2										0
18-042	Beef, mince patties, barbecued	MAC	1	264	29.6	16.2	0	0		7.1		98	20	3	15	0	0.7	3	18	0
18-507	Beef, mince, extra lean, stewed	MAC	1	137	24.7	4.2	0	0	0	1.83		75	14	2.3	10	1	0.6	3	20	0
18-039	Beef, mince, frozen, stewed	MAC	1	204	19.3	14.1	0	0		6.2		62	17	2.4	10	0	0.4	2	30	0
18-037	Beef, mince, microwaved	MAC	1	263	26.4	17.5	0	0	0	7.6		91	12	2	16	1	0.6	3	17	0
18-469	Beef, mince, raw	MAC	1	225	19.7	16.2	0	0	0	6.94	0.12	80	9	1.4	9	0	0.7	2	14	0
18-508	Beef, mince, raw, extra lean	MAC	1	130	21.9	4.2	0	0		2.08	0.05	90	10	1.5	11	0	0.5	2	16	0
19-607	Beef, mince, stewed	MR	1	139	10.9	9.9	2.5	0.6	0.3	3.79		283	11	0.83	5	0	0.4	0.8	5	0
18-470	Beef, mince, stewed	MAC	1	209	21.8	13.5	0	0	0	5.72	0.16	73	20	2.7	14	13	0.8	2	17	0
19-606	Beef, mince, with vegetables, stewed	MR	1	122	9.2	7.2	5.7	2.3	1.2	3.04		254	18	0.78	5	334	0.3	1	6	0
19-664	Beef, minced, stewed with onions, extra lean	MR	1	113	12.1	3.6	2.5	0.6	0.3	1.24		288	11	0.88	6	0	0.3	0.8	5	0
18-045	Beef, rump steak, barbecued, lean	MAC	1	176	31.2	5.7	0	0	0	2.4		78	8	3.2	11	1	0.7	3	10	0
18-046	Beef, rump steak, barbecued, lean and fat	MAC	1	203	29.5	9.4	0	0		4		74	8	3	11	0	0.6	2	11	0
18-472	Beef, rump steak, fried in corn oil, lean and fat	MAC	1	228	28.4	12.7	0	0	0	4.9		71	5	2.7	9	1	0.6	2	5	0
18-473	Beef, rump steak, fried in corn oil, lean only	MAC	1	183	30.9	6.6	0	0	0	2.41	0.09	78	5	3	9	1	0.7	2	5	0
18-051	Beef, rump steak, from steakhouse, lean and fat	MAC	1	213	27.5	11.4	0	0		4.9		66	7	2.2	11	0	0.6	2	18	0
18-050	Beef, rump steak, from steakhouse, lean only	MAC	1	162	29.8	4.7	0	0	0	2		72	7	2.4	11	1	0.7	2	17	0
18-474	Beef, rump steak, grilled, lean only	MAC	1	177	31	5.9	0	0	0	2.5		74	7	3.6	12	1	0.4	3	5	0
18-043	Beef, rump steak, raw, lean	MAC	1	125	22	4.1	0	0		1.7		60	4	2.1	11	0	0.5	2	16	0
18-471	Beef, rump steak, raw, lean and fat	MAC	1	174	20.7	10.1	0	0	0	4.3		56	4	2.7	11	0	0.4	2	5	0
18-052	Beef, rump steak, strips, stir-fried in corn oil, lean	MAC	1	208	32.3	8.8	0	0	0	3.3		78	7	2.6	12	0	0.7	3	5	0
18-053	Beef, rump steak, strips, stir-fried in corn oil, lean and fat	MAC	1	248	29.7	14.4	0	0		5.6		71	7	2.4	12	0	0.6	2	7	0
18-056	Beef, silverside, pot-roasted, lean	MAC	1	193	34	6.3	0	0		2.5		58	5	2.8	16	0	0.8	2	7	0
18-057	Beef, silverside, pot-roasted, lean and fat	MAC	1	247	31	13.7	0	0		5.6	0.12	54	5	2.5	16	0	0.6	2	9	0
18-054	Beef, silverside, raw, lean	MAC	1	134	23.8	4.3	0	0		1.6		62	6	2	6	0	0.5	2	16	0
18-055	Beef, silverside, raw, lean and fat	MAC	0.99	215	20.4	14.8	0	0		5.9		53	5	1.7	6	0	0.4	2	15	0
18-060	Beef, silverside, salted, boiled, lean	MAC	1	184	30.4	6.9	0	0	0	2.5		1020	10	2	11	1	0.7	2	12	0
18-061	Beef, silverside, salted, boiled, lean and fat	MAC	1	224	27.9	12.5	0	0		4.7		940	12	1.8	11	0	0.6	2	12	0
18-058	Beef, silverside, salted, raw, lean	MAC	1	140	19.2	7	0	0		2.5		640	4	1.5	9	0	0.4	2	13	0
18-059	Beef, silverside, salted, raw, lean and fat	MAC	1	227	16.3	18	0	0		6.8		550	6	1.3	8	0	0.3	2	12	0
18-062	Beef, sirloin joint, roasted, lean	MAC	1	188	32.4	6.5	0	0		2.9		55	7	2	15	0	0.7	3	7	0
18-063	Beef, sirloin joint, roasted, lean and fat	MAC	1	233	29.8	12.6	0	0		5.6		53	7	1.9	15	0	0.6	3	11	0
18-066	Beef, sirloin steak, fried in corn oil, lean	MAC	1	189	28.8	8.2	0	0		3.4		69	6	2.3	11	0	0.7	2	17	0
18-067	Beef, sirloin steak, fried in corn oil, lean and fat	MAC	0.99	233	26.8	14	0	0		6		64	6	2.1	12	0	0.5	2	19	0
18-074	Beef, sirloin steak, from steakhouse, lean	MAC	1	172	31.5	5.1	0	0		2.2		76	7	2.5	12	0	0.7	3	18	0
18-075	Beef, sirloin steak, from steakhouse, lean and fat	MAC	1	215	29.6	10.7	0	0		4.6		71	7	2.3	13	0	0.6	2	20	0
18-070	Beef, sirloin steak, grilled medium-rare, lean	MAC	1	176	26.6	7.7	0	0		3.4	0.07	65	7	1.4	13	6	0.5	2	14	0
18-071	Beef, sirloin steak, grilled medium-rare, lean and fat	MAC	0.99	213	24.8	12.6	0	0		5.6		60	7	1.3	13	0	0.4	2	15	0
18-068	Beef, sirloin steak, grilled rare, lean	MAC	1	166	26.4	6.7	0	0		3		63	6	2.1	10	0	0.6	2	15	0
18-069	Beef, sirloin steak, grilled rare, lean and fat	MAC	1	216	25.1	12.8	0	0		5.8		60	6	2	11	0	0.5	2	18	0
18-072	Beef, sirloin steak, grilled well-done, lean	MAC	1	225	33.9	9.9	0	0		4.4		81	7	2.7	13	0	0.8	3	20	0
18-073	Beef, sirloin steak, grilled well-done, lean and fat	MAC	0.99	257	31.8	14.4	0	0		6.5		76	7	2.5	14	0	0.7	3	21	0
18-064	Beef, sirloin steak, raw, lean	MAC	1	135	23.5	4.5	0	0		2		70	5	1.6	11	0	0.5	2	16	0
18-065	Beef, sirloin steak, raw, lean and fat	MAC	1	201	21.6	12.7	0	0		5.6		62	5	1.5	11	0	0.4	2	17	0
18-082	Beef, stewing steak, frozen, stewed, lean	MAC	1	195	29.7	8.5	0	0		3.1		47	19	3	8	0	0.7	2	12	0
18-083	Beef, stewing steak, frozen, stewed, lean and fat	MAC	0.99	212	26.9	11.6	0	0		4.3		44	17	2.7	8	0	0.6	2	13	0
18-078	Beef, stewing steak, pressure cooked, lean	MAC	1	199	35.1	6.5	0	0		2.4		60	19	2.8	13	0	0.8	3		0
18-079	Beef, stewing steak, pressure cooked, lean and fat	MAC	1	217	34	9	0	0		3.4		60	18	2.7	14	0	0.7	3		0
18-076	Beef, stewing steak, raw, lean	MAC	1	122	22.6	3.5	0	0	0	1.4		69	5	2.1	12	0	0.8	2	5	0
18-077	Beef, stewing steak, raw, lean and fat	MAC	1	146	22.1	6.4	0	0	0	2.6		66	5	2	13	0	0.7	2	6	0
18-080	Beef, stewing steak, stewed, lean	MAC	1	185	32	6.3	0	0	0	2.3		54	17	2.6	12	1	0.7	3	8	0
18-081	Beef, stewing steak, stewed, lean and fat	MAC	1	203	29.2	9.6	0	0	0	3.7	0.09	51	15	2.3	12	1	0.6	2	11	0
19-530	Beef, stir-fried with green peppers, homemade	MR	1	145	11.8	8	6.1	3.8		2.67		212	10	1.88	6	28	0.2	0.9	11	38
18-086	Beef, topside, microwaved, lean	MAC	1	181	35	4.6	0	0		1.9		60	8	2.8	13	0	0.8	3	67	0
18-087	Beef, topside, microwaved, lean and fat	MAC	1	228	32.1	11.1	0	0		4.7		55	7	2.6	12	0	0.7	3	61	0
18-084	Beef, topside, raw, lean	MAC	1	116	23	2.7	0	0		1.1		77	6	1.9	10	0	0.5	2	24	0
18-085	Beef, topside, raw, lean and fat	MAC	1	198	20.4	12.9	0	0		5.4		67	5	1.7	9	0	0.4	2	22	0
18-088	Beef, topside, roasted medium-rare, lean	MAC	1	175	32.2	5.1	0	0	0	2.1		66	5	2.5	9	0	0.4	2	14	0
18-089	Beef, topside, roasted medium-rare, lean and fat	MAC	1	222	29.9	11.4	0	0	0	4.8	0.11	62	5	2.3	10	0	0.4	2	15	0
18-090	Beef, topside, roasted well-done, lean	MAC	1	202	36.2	6.3	0	0		2.6		62	8	2.9	13	0	0.8	3	21	0
18-091	Beef, topside, roasted well-done, lean and fat	MAC	1	244	32.8	12.5	0	0		5.2		57	7	2.6	12	0	0.7	3	20	0
17-506	Beer, bitter, average (<4% ABV)	QA	1	30	0.3	0	2.2	2.2	0	0		6	8	0.1		0	0	0	5	0
17-208	Beer, bitter, best, premium	QA	1	33	0.3	0	2.2	2.2	0	0		8	9	0		0	0	0	8	0
17-748	Beer, bitter, strong (>5% ABV)	QA	1	42	0.3	0	2.2	2.2	0	0		8	9	0		0	0	0	8	0
13-633	Beetroot, cooked in unsalted water	DG	1	53	1.6	0.3	11.6	10.9	2.6	0.05		52	27	0.36	2	5	0	0	90	1
13-166	Beetroot, pickled, drained	DG	0.65	28	1.2	0.2	5.6	5.6		0		120	19	0.5		0	0	0	2	
13-164	Beetroot, raw	DG	0.8	36	1.7	0.1	7.6	7		0		66	20	1		3	0	0	150	5
16-003	Bele, raw	JA		67	15.3	0.7	0	0					370	1		0	0	2		0
13-807	Betel leaves, fresh	H	0.99	61	6.4	0.1	8.6					7	390	8.1		0	0	0		3
14-806	Betel nuts	GA	1	339	5.2	10.2	56.7					76	400	4.9		0	0	0		0
15-669	Bhaji, aubergine and potato, homemade	DR	1	135	1.8	8.8	13.4	3.2		0.61		6	24	0.81	1	18	0	0	8	5
15-670	Bhaji, aubergine, pea, potato and cauliflower, homemade	DR	1	72	2.9	2.5	10.7	4.3		0.24		10	24	1.19		34	0	0	19	13
15-672	Bhaji, cabbage and pea, with butter ghee, homemade	DR	1	177	3.4	14.2	9.7	7.1	4.8	8.31		251	59	1.16	8	240	0.1	0	22	17
15-673	Bhaji, cabbage and pea, with rapeseed oil, homemade	DR	1	180	3.4	14.5	9.7	7.1	4.8	1.01		11	59	1.18	2	68	0	0	22	17
15-674	Bhaji, cabbage and potato, with butter, homemade	DR	1	98	2.7	5.6	9.7	4.9	4.1	3.48		55	53	0.6	4	135	0.1	0	21	23
15-397	Bhaji, cabbage and potato, with rapeseed oil, homemade	DR	1	106	2.2	7	9.1	4.7		0.86		7	47	0.79	4	60	0	0	36	23
15-675	Bhaji, cabbage and potato, with vegetable oil	DR	1	108	2.7	6.8	9.6	4.9	4.1	0.48		7	52	0.61	2	65	0	0	21	23
15-016	Bhaji, cabbage and spinach	DR	1	198	3.6	17.1	7.8	3.8		1.8		480	110	1.8	5	260	0	0	54	18
15-671	Bhaji, cabbage, homemade	DR	1	77	2.8	4.5	6.8	5.9	4.4	0.32		8	62	0.66	2	99	0	0	23	32
15-676	Bhaji, carrot, potato and pea, with butter, homemade	DR	1	116	2.2	6.6	12.9	6.8	4.1	4.01		72	31	0.66	4	1143	0.1	0	11	6
15-677	Bhaji, carrot, potato and pea, with vegetable oil, homemade	DR	1	128	2.1	7.9	12.9	6.7	4.1	0.59		17	30	0.67	1	1063	0	0	22	6
15-679	Bhaji, cauliflower and potato, homemade	DR	1	106	3.3	6.8	10.1	2.8	2.3	0.52		17	39	2.07	0	30	0	0	28	26
15-680	Bhaji, cauliflower and vegetable, homemade	DR	1	117	3.1	9.1	6.6	4		5.28		89	52	2.19		186	0.1	0	26	28
15-678	Bhaji, cauliflower, homemade	DR	1	211	2.9	20.1	5.5	3.8	2.2	9.21		19	24	0.63		38	0	0	30	30
15-021	Bhaji, cauliflower, potato and pea, with butter	DR	1	145	3.5	11.3	8.2	2.5		7.1		400	23	1	6	138	0.1	0	29	17
15-022	Bhaji, cauliflower, potato and pea, with vegetable oil	DR	1	166	3.4	13.7	8.2	2.5		1.5		300	21	1	3	23	0	0	29	17
15-024	Bhaji, green bean	DR	1	91	2.2	7.6	5	4.1		0.7		460	46	1.9		70	0	0	37	7
15-025	Bhaji, karela, with butter ghee, homemade	DR	1	103	1.8	10.6	1.2	0		6.6			29	2.2		197	0.2	0	19	81
15-026	Bhaji, karela, with vegetable oil, homemade	DR	1	103	1.8	10.6	1.2	0		1.1			29	2.2		122	0	0	19	81
15-681	Bhaji, mushroom, homemade	DR	1	168	1.2	16.6	4.1	3.2	1.5	1.11		9	19	0.55	2	18	0	0	14	1
15-683	Bhaji, mustard leaves and spinach, homemade	DR	1	84	3.1	6.5	3.8	1.6		3.75		135	163	2.6		382	0.1	0		30
15-682	Bhaji, mustard leaves, homemade	DR	1	85	3	6.3	4.6	1.3		2.97		90	148	2.6		184	0.1	0		39
15-684	Bhaji, okra, Bangladeshi, with butter ghee, homemade	DR	1	97	2.4	6.2	7.7	5.6		3.5		7	112	0.96		119	0.1	0	29	8
15-685	Bhaji, okra, Bangladeshi, with vegetable oil, homemade	DR	1	97	2.4	6.4	7.7	5.6		0.55		7	112	0.97		49	0	0	29	8
15-686	Bhaji, okra, Islami, homemade	DR	1	201	4.6	17.1	8.9	7		1.36		75	234	2.63		136	0	0	62	16
15-687	Bhaji, pea, homemade	DR	1	363	5	34.6	9.3	3.2	3.8	21.58		306	38	2.31	19	485	0.4	0.1	21	9
15-688	Bhaji, potato and fenugreek leaves, homemade	DR	1	222	3.7	15.9	18.8					47	86	5.16		313	0	0		20
15-689	Bhaji, potato and green pepper, homemade	DR	1	134	1.5	9	12.7	2.6		0.63		3	13	0.42	4	23	0	0	18	27
15-690	Bhaji, potato and onion, homemade	DR	1	162	2.1	10.1	16.7	3.4	2.6	6.32		92	27	0.72	9	130	0.1	0	8	7
15-691	Bhaji, potato, onion and mushroom, homemade	DR	1	211	1.7	17.3	12.1	3.5	2.2	1.17		9	23	0.78	5	19	0	0	9	4
15-040	Bhaji, potato, spinach and cauliflower, homemade	DR	1	169	2.2	15.1	7.1	1.6		9.6		37	52	1	2	279	0.3	0	42	10
15-692	Bhaji, potato, with butter ghee, homemade	DR	1	161	2.2	9.8	16.6	1.5	2.1	5.7		4	24	1.08	3	123	0.1	0	7	9
15-693	Bhaji, potato, with vegetable oil, homemade	DR	1	161	2.2	10	16.6	1.5	2.1	0.69		4	24	1.09	3	4	0	0	7	9
15-695	Bhaji, spinach and potato, homemade	DR	1	192	3.6	14.1	13.4	1.6		0.98		102	124	1.84	5	419	0	0	53	16
15-694	Bhaji, spinach, homemade	DR	1	83	3.3	6.9	2.5	2.1		3.82		213	190	2.6	6	724	0.1	0	62	15
15-697	Bhaji, turnip and onion, homemade	DR	1	126	1.2	10.6	7.1	5.9		6.2		11	45	0.31		134	0.1	0	9	7
15-696	Bhaji, turnip, homemade	DR	1	179	1.3	16.4	6.5	5.4		9.59		17	60	1.17		207	0.2	0	8	10
15-047	Bhaji, vegetable, Punjabi, with butter	DR	1	108	3.5	7.2	8.2	5.5		4.3		450	41	1.5	5	422	0.1	0	31	12
15-048	Bhaji, vegetable, Punjabi, with vegetable oil	DR	1	120	3.5	8.6	8.2	5.5		1		390	40	1.5	3	35	0	0	31	12
15-698	Bhaji, vegetable, with butter, homemade	DR	1	185	1.9	15.3	10.3	4.7		9.49		145	30	0.77	9	740	0.2	0.1	13	10
15-699	Bhaji, vegetable, with rapeseed oil, homemade	DR	1	213	1.8	18.5	10.1	4.6		1.64		16	27	0.79	4	547	0	0	13	10
17-356	Bicarbonate of soda	WY	1	0	0	0	0	0		0		27380	0	0	0	0	0	0	0	0
19-454	Biryani, chicken, takeaway	MR	1	163	8.5	7.4	16.6	0.9	1.2	2.01	0.38	263	23	1.33	5		0.6			0
11-821	Biscuits, cheese flavoured	AM	1	494	10.5	28.1	53.2	2.7	4.5	11.67	0.1	882	263	2.08	0	49	0	0.2	35	0
11-816	Biscuits, cookies, chocolate chip, American style	AM	1	440	5.2	21.3	60.6	40.5	2.5	9.58	0.55	422	108	2.49	6	0	0	0.3	12	0
11-815	Biscuits, cookies, chocolate chip, standard	AM	1	471	5.4	24.9	60	30	3	12.15	0.12	298	117	2.3	6	0	0	0	36	0
11-807	Biscuits, digestive, half coated in chocolate	AM	1	488	6.3	25.7	61.8	24.3	2.1	12.68	0.08	351	100	2.14	8	0	0	0.1	7	0
11-799	Biscuits, digestive, plain	AM	1	463	6.2	21.3	65.6	17.5	3.8	7.71	0.08	561	95	1.8	0	0	0	0	11	0
11-803	Biscuits, digestive, with oats, plain	AM	1	480	6.4	22.9	66.4	25.9	7.2	5.94	0.12	328	34	2.15	0	0	0	0	13	0
11-809	Biscuits, fully coated with chocolate	AM	1	506	6.4	27.2	62.8	39.3	1.7	15.06	0.09	229	163	2.01	14	28	0	0	14	0
11-810	Biscuits, fully coated with chocolate, with cream	AM	1	496	5.2	28.2	59	37.4	3.1	15.81	0.07	174	146	2.95	14	2	0	0.1	9	0
11-811	Biscuits, fully coated with chocolate, with marshmallow	AM	1	413	4.5	19	59.9	41.4	2.7	10.64	0.13	132	102	1.68	14	0	0	0.2	8	0
11-798	Biscuits, ginger nuts	AM	1	443	4.8	15.7	75.3	31.3	2.2	7.26	0.05	429	43	1.5	0		0	0	11	0
11-952	Biscuits, gingernut, homemade	AM	1	459	4.5	19.8	70	32.6	2.1	12.27		626	142	1.92	9	246	0.2	0.1	4	0
11-808	Biscuits, iced	AM	1	406	4.8	10.8	77.1	44.6	0.6	4.98	0.05	274	74	1.2	0	25	0	0	7	0
11-804	Biscuits, jam filled	AM	1	428	5.2	14.4	74	33	1.2	6.75	0.04	164	121	1.11	0	0	0	0	0	0
11-1035	Biscuits, melting moments, homemade	AM	1	564	3.4	37.1	57.8			23.31		335	48	0.96		471	0.4	0.1	3	0
11-1060	Biscuits, oat based, chocolate, half coated	AM	1	489	6.6	24.9	63.9	33.1	6	9		271	80	2.13	12	17	0	0.5	12	0
11-1032	Biscuits, plain, homemade	AM	1	471	6.2	22.1	66	26.4	2	13.39		201	60	1.22	16	277	0.6	0.4	7	0
11-801	Biscuits, plain, reduced fat	AM	1	432	6.6	13.5	75.7	21.2	4.4	4.31	0.08	471	102	2.01	0	0	0	0	11	0
11-813	Biscuits, sandwich, cream	AM	1	477	5	23.3	65.8	29.9	3.1	13.31	0.05	188	118	2.19	8	2	0	0	11	0
11-797	Biscuits, semi-sweet	AM	1	444	6.4	15.1	75.4	20.3	2.7	5.08	0.12	358	157	2.03	0	0	0	0	12	0
11-806	Biscuits, short or sweet, half coated in chocolate	AM	1	506	6	24.2	70.3	35.5	1.4	12.5	0.27	249	123	2.4	8	22	0	0	8	0
11-796	Biscuits, short, sweet	AM	1	479	5.6	20.9	71.7	23.8	2.2	10.05	0.07	403	95	1.64	0	0	0	0	9	0
11-1034	Biscuits, wholemeal, homemade	AM	1	369	12.7	7.5	66.6	4.2	9.2	3.89		69	104	2.26	21	73	0.1	0.5	15	1
13-059	Black gram, chilki urad dahl, dried, split, boiled in unsalted water	DB	1	90	8	0.4	13.6	0.3		0.1		13	41	2		2	0	0	33	0
13-058	Black gram, chilki urad dahl, split, dried, raw	DB	1	287	26	1.4	42.5	1.3		0.2		40	130	6.3		6	0	0	132	0
13-061	Black gram, duhli urad dahl, split, dried, boiled in unsalted water	DB	1	96	8.1	0.4	15.1	0.3		0.1		13	23	2		2	0	0	33	0
13-060	Black gram, duhli urad dahl, split, dried, raw	DB	1	298	27.2	1.4	44	1.3		0.2		40	72	6.3		6	0	0	132	0
13-057	Black gram, urad gram, whole, dried, boiled in unsalted water	DB	1	89	7.8	0.4	13.6	0.3		0.1		13	49	2		2	0	0	33	0
13-056	Black gram, urad gram, whole, dried, raw	DB	1	275	24.9	1.4	40.8	1.3		0.2		40	150	6.3		6	0	0	132	0
19-114	Black pudding, dry-fried	MI	1	297	10.3	21.5	16.6	0.2		8.5		940	120	12.3	5	41	0.7	1	5	0
19-113	Black pudding, raw	MI	1	277	9.1	20.6	14.8	0.2		7.7	0.16	830	110	10.9	4		0.6	1	2	0
14-388	Blackberries, raw	FA	1	27	1.1	0.2	5.6	5.6	3.4	0		1	24	0.31	1	7	0	0	34	7
14-049	Blackberries, stewed with sugar	FA	1	56	0.7	0.2	13.8	13.8	2.4	0		1	32	0.5		10	0	0	5	9
14-050	Blackberries, stewed without sugar	FA	1	21	0.8	0.2	4.4	4.4		0		1	35	0.6		11	0	0	5	10
14-349	Blackberry and apple, stewed with sugar	FA	1	63	0.4	0.2	15.8	15.8		0.03		2	16	0.3		4	0	0	3	9
14-364	Blackberry and apple, stewed without sugar	F	1	28	0.5	0.2	6.4	6.4		0.03		2	17	0.31		5	0	0	15	13
17-845	Blackcurrant juice drink/squash, diluted	PCC	1	27	0	0	7.2	7.2	0	0		2	1	0.03	0		0	0	0	
17-737	Blackcurrant juice drink/squash, undiluted	PCC	1	204	0.1	0	54.2	54.2	0	0		16	8	0.2	0		0	0	0	
14-053	Blackcurrants, raw	FA	0.98	28	0.9	0	6.6	6.6		0		3	60	1.3		17	0	0		200
14-054	Blackcurrants, stewed with sugar	FA	1	58	0.7	0	15	15	2.8	0		2	47	1		13	0	0		115
14-055	Blackcurrants, stewed without sugar	FA	1	24	0.8	0	5.6	5.6		0		2	51	1.1		14	0	0		130
12-557	Blancmange, homemade	BR	1	96	3.3	1.6	18.1	11.7		1.02		41	114	0.04	29	19	0	0.8	7	1
16-170	Bloater, flesh only, grilled	JC	1	251	23.5	17.4	0	0		4.4		700	86	1.7		37	25	15	10	0
16-171	Bloater, flesh only, grilled, weighed with bones and skin	JC	0.65	163	15.3	11.3	0	0		2.9		450	56	1.1		24	16.2	1	6	0
14-325	Blueberries	FA	1	40	0.9	0.2	9.1	9.1	1.5	0.02		2	10	0.55	2	2	0	0	8	6
16-004	Boal, raw	JA		86	15.4	2.7	0	0					83	0.8				5		0
19-476	Bolognese sauce (with meat), homemade	MR	1	161	11.8	11.6	2.8	2.6	0.7	4.2		180	16	1.13	6	116	0.4	0.9	7	3
19-475	Bolognese sauce (with meat), made with extra lean minced beef, homemade	MR	1	108	13	4.9	2.8	2.6	0.6	1.49		186	16	1.19	8	116	0.3	0.9	8	3
16-005	Bombay duck	JA	0.75	283	61.7	4	0	0					1390	19.1		0	0			0
17-764	Bombay mix	SN	1	503	18.8	32.9	35.1	2.3	8.8	3.95	1.55	640	58	3.8		0	0	0		0
17-770	Bouillabaisse, homemade	WAA	1	139	11.3	10.5	2	1.7		1.34		54	29	0.8			0.1			1
17-766	Bounty bar and own brand equivalents	SEA	1	480	3.7	26.3	61	50.4	3.2	20.5		180	57	1.5		22	0.3	0	4	0
18-392	Brain, lamb, boiled	MG	1	126	11.6	8.8	0	0		2		210	11	1.4		0	0	8	6	17
11-906	Bran, wheat	AA	1	186	14.8	5.5	20.6	2.3	41.3	0.89	0.21	3	65	8.6	0	0	0	0	76	0
11-1036	Brandy snaps, homemade	AM	1	489	2.8	22.5	72.1	50.1	1.2	14.16		272	39	1.13	10	286	0.2	0.1	2	0
19-115	Brawn	MI	1	153	12.4	11.5	0	0				750	38	1		0		0	3	0
14-871	Brazil nuts, kernel only	GA	1	683	14.3	68.2	3.1	2.4		17.41	0	3	170	2.5	20	0	0	0	21	0
14-884	Brazil nuts, kernel only, weighed with shells	GA	0.46	314	6.5	31.4	1.4	1.1		8.01		1	78	1.1	9	0	0	0	10	0
11-1038	Bread pudding, homemade	AS	1	289	5.9	7.7	48	33.3				238	144	1.42				0.6	12	0
11-1144	Bread rolls, brown, crusty	AF	1	255	10.3	2.8	50.4	1.9		0.6		380	100	3.2	7	0	0	0	63	0
11-983	Bread rolls, brown, soft	AG	1	236	9.9	3.2	44.8	2.8	4.3	1.1		380	201	2.4	6	0	0	0	57	0
11-984	Bread rolls, malted wheat	AG	1	238	10	4.2	42.7	3	4.4	1.08		370	209	1.9	8	0	0	0	78	0
11-985	Bread rolls, white, crusty	AG	1	262	9.2	2.2	54.9	2.7	2.9	0.51		400	177	1.7	4	0	0	0	31	0
11-1006	Bread rolls, white, soft	AF	1	254	9.3	2.6	51.5	2.6	2.6	0.62		400	184	1.5	4	0	0	0	27	0
11-986	Bread rolls, wholemeal	AG	1	244	10.4	3.3	46.1	2.6	5.5	0.8		380	87	2.4	6	0	0	0	57	0
17-664	Bread sauce, made with semi-skimmed milk, HOMEMADE	WCD	1	97	4	2.5	15.6	5.4		1.43		93	105	0.36	22	28	0	0.6	9	1
17-771	Bread sauce, made with skimmed milk, homemade	WCD	1	88	4.2	1.4	15.5	5.1	0.5	0.41		142	110	0.46	21			0.6	6	1
17-772	Bread sauce, made with whole milk, homemade	WCD	1	108	4.1	3.7	15.4	5	0.5	1.9		141	107	0.46	22			0.6	6	1
11-971	Bread, brown, average	AF	1	207	7.9	2	42.1	3.4	5	0.43		400	186	2.2	6	0	0	0	45	0
11-1136	Bread, brown, toasted	AF	1	266	10.1	2.6	54	4.4	6.4	0.55		513	238	2.82	8	0	0	0	29	0
11-969	Bread, ciabatta	AF	1	271	10.2	3.9	52	3.1	3.3	0.57		350	121	1.4	10	0	0	0	21	0
11-937	Bread, garlic and herb, retail	AF	1	348	7	16.7	45.1	2.9	2.7	8.63	0.32	476	126	1.57	3	188	0	0.1	11	0
11-462	Bread, malt, fruited	AF	1	295	7.8	2.3	64.9	22.6	3.5	0.52		246	104	1.7	27	0	0	0	34	0
11-972	Bread, malted wheat	AF	1	237	9.6	2.3	47.4	2.9	5.3	0.58		400	209	1.9	8	0	0	0	88	0
11-910	Bread, naan, peshwari naan, takeaway and retail	AF	1	251	7.6	7.9	39.8	1.6	5.6	3.13		390	226	1.37		40		0	22	0
11-973	Bread, naan, retail	AF	1	285	7.8	7.3	50.2	3.1	2.9	0.97		360	187	1.6		7	0.1	0	15	0
11-974	Bread, pitta, white	AF	1	255	9.1	1.3	55.1	3	2.3	0.2		400	138	1.9		0	0	0	20	0
11-947	Bread, seeded	AF	1	270	9.9	7.4	43.8	3.8	6.2	1		360	150	2.3			0			0
11-1117	Bread, soda, made with white flour, homemade	AF	1	261	7.6	1.6	57.3	2.3	2.7	0.73		150	114	1.34	12	8	0	0.3	7	1
11-975	Bread, wheatgerm	AF	1	220	11.1	3.1	39.5	3.8	5.7	0.72		390	212	2.9		0	0	0	38	0
11-1003	Bread, white, 'with added fibre'	AF	1	224	8.7	2.2	45.1	3.5	4.8	0.42		370		2	0	0	0	0	33	0
11-1004	Bread, white, 'with added fibre', toasted	AF	1	266	10.4	2.6	53.7	4.2	5.7	0.5		440		2.38	0	0	0	0	20	0
11-1145	Bread, white, average	AF	1	236	8.7	2.1	48.7	3	2.9			400	155	1.5		0	0	0	29	0
11-923	Bread, white, crusty bloomer, unsliced, fresh, large	AF	1	247	9.2	1.6	52.3	2.8	2.8	0.39		400	172	1.3	4	0	0	0	24	0
11-976	Bread, white, Danish style	AF	1	228	9.1	2.7	44.5	3	3.1	0.5		400	130	1.7		0	0	0	44	0
11-977	Bread, white, farmhouse or split tin	AF	1	241	9	2	49.9	2.9	2.9	0.49		400	172	1.3	4	0	0	0	23	0
11-978	Bread, white, French stick	AF	1	263	9	1.9	56.1	2.8	3.3	0.34		400	121	1.4	10	0	0	0	29	0
11-979	Bread, white, premium	AF	1	230	8.3	2.3	47	2.7	2.8			400	177	1.5		0	0	0	23	0
11-980	Bread, white, sliced	AF	1	219	7.9	1.6	46.1	3.4	2.5	0.29		400	177	1.6	4	0	0	0	25	0
11-1137	Bread, white, sliced, fried in rapeseed oil	AF	1	498	8.1	32.2	46.8	3.5	2.5	2.3		406	180	1.6	4	0	0	0	13	0
11-1001	Bread, white, toasted	AF	1	267	9.7	2	56.2	4.1	3	0.35		490	216	1.95	5	0	0	0	30	0
11-981	Bread, wholemeal, average	AF	1	217	9.4	2.5	42	2.8	7	0.46		400	106	2.4		0	0	0	40	0
11-982	Bread, wholemeal, toasted	AF	1	255	11.2	2.9	49.2	3.2	8.2	0.54		470	124	2.81		0	0	0	46	0
13-168	Breadfruit, boiled in unsalted water	DG	1	119	1.6	0.4	29	1.5				1	18	0.9		5	0	0		20
13-167	Breadfruit, raw	DG	0.71	95	1.3	0.3	23.1	1.2				1	19	1		4	0	0		29
14-895	Breadnut seeds, dried	G	1	367	8.6	1.7	73.8		14.9	0.5		53	94	4.6		22	0	0	113	47
11-826	Breadsticks, plain	AM	1	389	10.9	8.1	72.9	3.3	3.7	6.01	0.03	817	31	1.96	0	0	0	0	21	0
11-763	Breakfast cereal, bran flakes, fortified	AI	1	333	9.6	2.2	73.3	21	13.4	0.31	0.07	360	44	13.5	0	0	4.6	2.3	367	0
11-767	Breakfast cereal, bran type cereal, fortified	AI	1	267	12.4	3.4	49.7	20	24.6	0.53	0.15	360	329	10.7	3	9	3.9	1.7	200	
11-746	Breakfast cereal, cornflakes, crunchy / honey nut coated, fortified	AI	1	384	5.3	4.2	86.6	37.4	3.8	0.73	0.01	350	15	12	0	21		2	396	0
11-742	Breakfast cereal, cornflakes, fortified	AI	1	376	7.1	0.8	90.9	7.3	2.6	0.14	0.01	450	3	11.8	0	21	4.7	1.9		0
11-749	Breakfast cereal, cornflakes, frosted, fortified	AI	1	350	4.7	0.5	87	38.3	2	0.09		300	456	12	9	21	4.7	1.7		0
11-745	Breakfast cereal, cornflakes, unfortified	AI	1	378	7.1	0.8	91.4	3	2.6	0.14		410	7	0.4	0	21	0	0	7	0
11-938	Breakfast cereal, crunchy clusters type, without nuts, unfortified	AI	1	399	7.2	11.6	71	25.3	7.2	4.15	0.19	41	40	2.68	2	0	0	0	90	0
11-939	Breakfast cereal, crunchy/crispy muesli type cereal, with nuts, unfortified	AI	1	450	8.4	20.5	61.9	23.1	7.9	4.61	0.31	138	46		3	0	0	0	21	0
11-779	Breakfast cereal, fruit and fibre type, fortified	AI	1	348	8	5.8	70.3	26.2	8.6	2.65	0.04	350	47	10.9	2	0			210	0
11-755	Breakfast cereal, honey loops and hoops, including Honey and Nut Cheerios, fortified	AI	1	349	6.6	3.1	78.7	34.7	4.3	0.67	0.05	280	265	9.4	0		4.5	2.1	170	67
11-792	Breakfast cereal, instant hot oat, plain, raw, fortified	AI	1	352	11	7.3	64.6	0.5	8.5	1.2	0.08	5	1336	11.9	5	0	4.3	2.1	170	0
11-760	Breakfast cereal, malted flake, fortified	AI	1	373	11.8	1.4	83.4	17.2	3	0.27	0.03	380	66		14	0	8.3	3.4	300	134
11-761	Breakfast cereal, malted wheat, fortified	AI	1	339	8.7	2.3	75.7	20.3	8.6	0.32	0.09	250	36	10.6	3	0	0.4	1.9	150	0
11-1019	Breakfast cereal, multigrain hoops, fortified	AI	1	368	7.9	3.8	80.7	22.4	5.7	0.7		330	460	14.7				1.9	200	71
11-795	Breakfast cereal, Oat, instant, flavoured, unfortified, made up with semi-skimmed milk	AI	1	98	4.4	2.4	15.6	7.8	1	1.1	0.02	70	115	0.47	23	16	0	0	10	0
11-793	Breakfast cereal, oat, instant, plain, fortified, cooked, made up with semi-skimmed milk	AI	1	95	4.9	2.5	14.2	4.2	2	1.08	0.02	40	323	2	30	17	0.7	1.1	36	0
11-757	Breakfast cereal, puffed wheat, honey coated, fortified	AI	1	355	4.7	1.2	86.8	36.8	3.1	0.16	0.05	20	16	8	0	0	0	0	13	0
11-756	Breakfast cereal, puffed wheat, unfortified	AI	1	341	13.2	2	72	0.2	7.8	0.34	0.06	2	27	2.54	0	0	0	0	13	0
11-753	Breakfast cereal, rice, chocolate flavoured, fortified	AI	1	375	4.6	2.3	89.6	37.7	2	1.2	0.01	320	456	11	0	0	4.6	1.9	180	0
11-750	Breakfast cereal, rice, toasted/crisp, fortified	AI	1	374	5.7	1	91.2	12.4	0.7	0.22	0.01	370	9	11	0	0	4.6	1.8	180	0
11-754	Breakfast cereal, Ricicles, Kellogg's	AI	1	377	3.8	0.4	95.4	39.1	0.3	0.09	0.01	460		7.9		0	4.2	0.9	177	0
11-777	Breakfast cereal, shredded wheat type with fruit, unfortified	AI	1	326	8.4	1.7	74	18.7	8.8	0.25	0.06	21	34	3.5		5	0.1	0	112	0
11-775	Breakfast cereal, shredded wheat type, unfortified	AI	1	333	10.9	2.5	71.2	0.6	12.2	0.34	0.07	4	39	2.8	0	0	0	0	27	0
11-778	Breakfast cereal, Shredded Wheat, honey nut, Nestle	AI	1	361	9.8	5.4	72.8	19.6	9.2	1.83	0.06	7	35	2.3	0	0	0	0		0
11-762	Breakfast cereal, wheat and multigrain, chocolate flavoured, fortified	AI	1	375	6.5	4.1	83.2	30.5	6.3	1.37	0.18	180		10.7	2	0		1.4	171	
11-773	Breakfast cereal, wheat biscuits, Weetabix type, fortified	AI	1	332	10.5	1.9	72.7	3.9	9.7	0.26	0.07	260	30	11.9	0	0	0	0	170	0
11-774	Breakfast cereal, wheat biscuits, Weetabix type, unfortified	AI	1	332	10.5	1.9	72.7	3.9	9.7	0.26	0.07	278	36	3.45	0	0	0	0	36	0
16-006	Bream, Sea, raw	JA		96	17.5	2.9	0	0				110	40	0.5				2		0
15-700	Broccoli in cheese sauce, made with semi-skimmed milk, homemade	DR	1	118	7.3	7.5	5.9	3	2.7	4.52		130	169	0.74	17	142	0.1	0.6	33	25
15-701	Broccoli in cheese sauce, made with skimmed milk, homemade	DR	1	114	7.3	6.9	5.9	3	2.5	4.18		130	170	0.75	17	135	0.1	0.6	33	24
15-702	Broccoli in cheese sauce, made with whole milk, homemade	DR	1	124	7.3	8.2	5.8	2.9	2.5	5		129	168	0.74	18	149	0.1	0.6	34	24
13-583	Broccoli, green, boiled in salted water	DG	1	28	3.3	0.5	2.8	1.6	2.8	0.12		150	35	0.6	2	100	0	0	34	44
13-503	Broccoli, green, boiled in unsalted water	DG	1	28	3.3	0.5	2.8	1.6	2.8	0.12		6	35	0.6	2	100	0	0	34	44
13-502	Broccoli, green, raw	DG	0.56	34	4.3	0.6	3.2	1.9	4	0.15	0.17	9	48	1.06	2	97	0	0	95	79
13-504	Broccoli, green, steamed	DG	1	34	4.1	0.5	3.5	2	3.8	0.12		7	44	0.75	2	61	0	0	72	60
13-176	Broccoli, purple sprouting, boiled in unsalted water	DG	1	19	2.1	0.6	1.3	0.9		0.1		6	110	1	2	64	0	0	140	44
13-174	Broccoli, purple sprouting, raw	DG	0.64	35	3.9	1.1	2.6	2.1		0.2		10	200	1.9	2	114	0	0	195	110
17-706	Brown fruity sauce	WCN	1	98	1.2	0.1	22.2	19.6		0		510	35	1.2		7	0	0	8	0
17-678	Brown sauce, reduced salt/sugar	WCN	1	88	0.7	0.1	20	14.1		0		390	23	0.8		7	0	0	5	0
11-1127	Brownies, chocolate, homemade	AN	1	506	6.2	30.8	54.3	46.1		16.43		187	44	1.75	18	256	0.8	0.6	14	0
13-630	Brussels sprouts, boiled in unsalted water	DG	1	32	3.1	0.4	4.2	3.7	3.2	0.09		5	26	0.6	1	27	0	0	124	40
13-177	Brussels sprouts, raw	DG	0.69	42	3.5	1.4	4.1	3.1		0.3		6	26	0.7	1	36	0	0	135	115
15-704	Bubble and squeak, fried in rapeseed oil, homemade	DR	1	126	1.7	9	10.1	1.6	1.9	0.62		3	31	0.39	1	27	0	0	30	28
15-703	Bubble and squeak, fried in sunflower oil, homemade	DR	1	128	1.7	9.1	10.2	1.6	1.9	1.11		3	30	0.39	1	27	0	0	29	27
11-006	Buckwheat, groats	AA	1	364	8.1	1.5	84.9	0.4				1	12	2			0	0		0
17-823	Build up, powder, shake, assorted flavours	PAA	1	325	20.5	0.7	63	62	8.2	0.4		250	725	13.38	150	900	4.5	2.3	180	65
17-728	Build-up powder, soup, assorted flavours	PAA	1	407	14.4	14.9	57.3	14.3	6.5	4.6		980	763	10.5	102	583	3.6	1.6	146	60
19-651	Burger, beef, 62-85% beef, raw	MBG	1	219	15.9	15.2	4.9	2.7	0.7	5.72		330	32	2.1		4		2	12	0
19-546	Burger, beef, 62-85%, beef, grilled	MBG	1	229	18.3	13.8	8.5	2.1	0.6	5.22		440	40	2.5		5		2	24	0
19-490	Burger, beef, 98-99% beef, fried in vegetable oil	MBG	1	329	28.5	23.9	0.1	0.1	0.7	10.7	0.11	470	12	2.8	13	0	1.9	3	8	0
19-491	Burger, beef, 98-99% beef, grilled	MBG	1	326	26.5	24.4	0.1	0.1	0.7	10.9		400	10	2.5	12	0	1.8	3	10	0
19-492	Burger, beef, 98-99% beef, raw	MBG	1	291	17.1	24.7	0.1	0.1	0.5	10.71	0.12	290	7	1.7	8	0	1.2	2	9	0
19-553	Burger, beef, fried in rapeseed oil, homemade	MR	1	297	23.9	21.9	1.1	0.8	0.3	8.32		109	20	1.83	16	15	1.2	2.6	17	0
19-555	Burger, beef, grilled, homemade	MR	1	288	25	20.3	1.1	0.9	0.3	8.54		114	21	1.92	17	15	1.2	2.2	20	0
19-554	Burger, beef, with bun, fried in rapeseed oil, homemade	MR	1	291	21	18.6	10.3	1.1	0.2	6.93		194	41	1.92	17			2.1	23	0
19-556	Burger, beef, with bun, grilled, homemade	MR	1	283	21.9	17.4	10.3	1.1		7.11		198	42	1.99	17			1.8	25	0
19-493	Burger, Big Mac, takeaway	MBG	1	232	13.1	11.2	20.9	3.9	1.9	4.7		390	68	0.9			0.3			1
19-545	Burger, cheeseburger, takeaway	MBG	1	254	13.6	10.4	28.3	5.7	1.4	4.9		560	85	1.1	15	28	0.3	2	23	
19-315	Burger, chicken, takeaway	MBG	1	235	12.5	10.8	23.4		1.3			560	19	0.4						
18-502	Burger, chicken/turkey, coated, retail, grilled	MCA	1	266	14.2	15.5	18.7	0.9	0.8	2.63	0.76	383	41	0.98	3	0	0	2.8	21	0
19-544	Burger, hamburger, takeaway	MBG	1	246	13.5	8.3	31.2	6.6	1.8	3.5		480	40	1.2	13		0.3	1	24	
19-487	Burger, Quarter Pounder with cheese, takeaway	MBG	1	263	16.3	13.2	21.2	5.5	1.6	6.8		463	110	1			0.2			0
19-514	Burger, Whopper, takeaway	MBG	1	223	10.4	12.1	19.2	4.2	1.2	3.3		357	50	1.8	13	23	0.2	1	25	2
17-685	Butter, salted	OA	1	744	0.6	82.2	0.6	0.6	0	52.09	0.68	730	18	0	38	1060	0.9	0.3	0	0
17-655	Butter, spreadable (75-80% fat)	OA	1	715	0.4	79.1	0.5	0.5	0	34.15	2.55	484	11	0.04	4	562	0.6	0.1	0	0
17-656	Butter, spreadable, light (60% fat)	OA	1	547	0.5	60.2	0.8	0.8	0	25.7	1.93	467	17	0.25	8	437	0.4	0.1	0	0
17-661	Butter, unsalted	OA	1	744	0.6	82.2	0.6	0.6	0	52.09	0.68	8	18	0	38	1060	0.9	0.3	0	0
17-001	Butteroil, unsalted	OB	1	896	0.6	99.3	0	0		65.6		15	18	0.2	46	1078	0.9	0	0	0
19-631	Cabbage leaves, stuffed with lamb and rice, homemade	MR	1	100	7.1	4.2	8.3	1.6	1.5	1.8		153	30	0.76	5		0.3	0.5		7
13-581	Cabbage, average, boiled in unsalted water	DG	1	17	1.1	0.2	2.8	2.8	2.2	0.02		5	47	0.34	1	27	0	0	38	32
13-582	Cabbage, average, raw	DG	1	26	1.8	0.2	4.4	4.4	3.5	0.02		7	56	0.45	2	38	0	0	65	48
13-187	Cabbage, Chinese, raw	DG	0.52	12	1	0.2	1.4	1.4		0		7	54	0.6		0	0	0	77	21
13-511	Cabbage, green, boiled in unsalted water	DG	1	17	1.5	0.2	2.3	2.3	2.2	0.04		5	54	0.4	1	53	0	0	40	45
13-510	Cabbage, green, raw	DG	0.87	27	2.4	0.2	4.1	4.1	4.1	0.04		7	56	0.52	1	76	0	0	45	48
13-540	Cabbage, red, boiled in unsalted water	DG	1	15	0.8	0.3	2.3	2	2.3	0		6	44	0.3	2	2	0	0	31	32
15-705	Cabbage, red, cooked with apple	DR	1	57	0.9	2.6	7.9	7.5	0.1	0.77		30	46	0.33	2			0	14	21
13-190	Cabbage, red, raw	DG	0.91	21	1.1	0.3	3.7	3.3	2.9	0		8	60	0.4	2	3	0	0	39	55
13-584	Cabbage, white, boiled in unsalted water	DG	1	16	0.8	0.1	3.2	3.2	2.1	0		5	39	0.27	1	0	0	0	35	18
13-509	Cabbage, white, raw	DG	0.9	24	1.2	0.1	4.8	4.8	3	0		7	56	0.39	2	0	0	0	84	47
11-740	Cake bars, chocolate	AN	1	430	5	21.6	57.5	41.5	1.9	9.9	0.29	235	96	1.64	14	42	1.3	0	4	0
11-916	Cake rusks	AM	1	452	8.7	23.1	55.7	24.6	1.6	8.08		359	119	1.51		0		0.2	21	0
11-835	Cake, battenberg, retail	AN	1	354	4.4	9.9	65.9	56.8	1.5	3.08	0.44	137	107	0.58				0.1	8	0
11-836	Cake, carrot, iced, retail	AN	1	374	4.2	20.2	46.8	34.5	1.9	5.14	1.03	220	101	0.92		162	0	0.2	9	2
11-1041	Cake, carrot, with topping, homemade	AN	1	346	4	21.1	37.7	23.7	1.5	5.19		214	81	0.83				0.2	11	1
11-1044	Cake, cherry, homemade	AN	1	398	5	14.4	66.5	40		4.67		227	61	1.17				0.6	7	0
11-527	Cake, chocolate fudge	AN	1	358	5.2	14.3	55.7	43.5	1.9	4.57		265	67	3.11		35	0.4	0	7	0
11-1046	Cake, chocolate, not filled, homemade	AN	1	438	7.3	24.1	51.3	28.5		8.28		351	63	1.8				0.8	12	0
11-1047	Cake, chocolate, with butter icing, homemade	AN	1	452	5.8	25.2	53.8	35.7		10.43		334	52	1.49				0.6	10	0
11-830	Cake, chocolate, with filling and icing, retail	AN	1	413	4.5	23.7	48.6	36.6	2.9	9.46	0.88	259	144	3.06	14	49	0.4	0.2	13	0
11-1053	Cake, coconut, homemade	AN	1	423	6.7	22.1	52.6	21.3		10.44		388	83	1.42				0.6	9	0
11-829	Cake, fruit, retail	AN	1	334	4.5	12.1	55.2	39.6	3	4.64	0.44	193	74	1.55		39	0	0.1	0	0
11-1005	Cake, fruit, rich, homemade	AN	1	349	4	11.1	61.5	49.6		6.48		133	73	2		140	0.5	0.4	11	0
11-991	Cake, fruit, rich, iced, homemade	AN	1	355	3.7	9.6	67	58.9		4.53		98	61	1.56		94	0.4	0.3	10	0
11-1072	Cake, fruit, wholemeal, homemade	AN	1	366	5.8	14.1	52.4	29.2		4.59		240	70	1.63				0.4	8	0
11-1090	Cake, lardy, homemade	AN	1	369	6.7	15.7	53.7	10	2.3	6.44		18	104	1.29	17	8		0.3	29	1
11-833	Cake, loaf, retail	AN	1	323	3.3	11	56.2	33.5	1.4	3.16	0.41	366	34	0.52		26		0.2	6	0
11-957	Cake, sponge, fatless, homemade	AN	1	292	9.9	5.6	53.9	30.6	1.2	1.59		91	57	1.62	29	73	1.9	1.6	16	0
11-956	Cake, sponge, homemade	AN	1	463	6.4	26.4	53.1	30.3	1.1	15.69		430	109	1.04	25	338	1.2	0.9	9	0
11-832	Cake, sponge, soft iced, retail	AN	1	368	4.8	15.8	55	39	1.3	6.21	0.5	251	81	0.9	0	45	0	0.2	0	
11-1118	Cake, sponge, with butter icing, homemade	AN	1	476	4.5	27.3	56.2	40	0.8	16.57		382	79	0.82	22	350	0.9	0.7	6	0
11-532	Cake, sponge, with dairy cream and jam, frozen	AN	1	280	4.3	10.9	43.9	24.3	2.7			218	33	0.42	12	84	0.4	0.3	7	0
11-831	Cake, sponge, with jam and butter cream, retail	AN	1	354	3.7	14.8	55.1	37.6	1.2	6.96	0.36	220	72	0.68	7	116	0	0.4	0	0
11-1125	Cake, Swiss roll, homemade	AN	1	286	7.4	4.2	58.4	42.2	0.8	1.18		75	45	1.23	23	54	1.4	1.2	12	2
11-834	Cake, Swiss rolls, chocolate covered and filled, retail	AN	1	414	4.5	22.7	51	41.2	3.1	11.68	0.35	259	85	2.66	14	49	0	0.2	13	0
11-840	Cakes from 'healthy eating' ranges	AN	1	257	3.3	2.5	58.8	47.4	2.6	1.22	0.06	70	103	0.88	0	7	0	0.2	0	
11-990	Cakes, crispie, homemade	AN	1	460	5.5	18	73.7	43		10.64	0.05	169	23	5.67	2	15	1.7	0.7		0
11-839	Cakes, fancy iced, individual, retail	AN	1	381	3.3	16.8	57.6	44.1	1.1	5.86	0.76	275	72	0.92	0	0	0	0.2	7	0
16-404	Calamari, coated in batter, baked	JM	1	288	8.5	17.5	25.9	0	1.9	2.07	0.25	1182	41	0.52	3	64	0	1.7	3	0
15-706	Callaloo and cho cho, homemade	DR	1	77	1.9	6.6	2.6	2.2		2.84		119	105	1.32		400	0	0		10
15-707	Callaloo and okra, homemade	DR	1	73	1.8	6.4	2.2	1.9		2.75		98	98	1.11		327	0	0	32	8
15-708	Cannelloni, spinach, homemade	DR	1	140	5.2	6.9	15.4	2		1.81		74	122	0.61		140		0.4		2
15-709	Cannelloni, vegetable, homemade	DR	1	155	4.9	8.5	15.5	2.4		2.87		65	102	0.42		115		0.4	4	3
17-649	Caramel bars and sweets, chocolate covered	SEA	1	493	4.2	23.6	70.2	56	0.7	13.78	0.07	160	154	1.27	40	93	0	0	4	0
13-808	Caraway seeds	H	1		19.8	14.6				0.6		17	950	32.3		36	0	0	0	0
19-558	Carbonnade of Beef, homemade	MR	1	134	12.7	6.5	5.2	2.7	0.8	2.12		230	18	1.21		1	0.4	0.8	6	0
13-809	Cardamom, ground	H	1		10.8	6.7						18	130	100		0	0	0	0	0
16-172	Carp, raw	JA	0.54	112	17.5	4.7	0	0		0.9		43	47	0.9				2		0
13-607	Carrot juice	DG	1	24	0.5	0.1	5.7	5.7	0.6	0		51	16	0.2	0	1355	0	0	12	
13-497	Carrots, old, boiled in unsalted water	DG	1	29	0.5	0.5	6	5.5	2.8	0.15		29	31	0.34	0	1850	0	0	8	3
13-498	Carrots, old, microwaved	DG	1	32	0.6	0.2	7.5	7.2	2.8	0.06		44	36	0.25	0	1887	0	0	17	3
13-496	Carrots, old, raw	DG	0.71	34	0.5	0.4	7.7	7.2	3.9	0.1	0.01	27	26	0.23	0	1961	0	0	8	2
13-449	Carrots, young, boiled in unsalted water	DG	1	22	0.6	0.4	4.4	4.2		0.1		23	30	0.4	2	1284	0	0	17	2
13-565	Carrots, young, canned in water, re-heated, drained	DG	0.61	20	0.5	0.3	4.2	3.7	2.6	0.1		0	25	0.6		345	0	0	8	1
13-448	Carrots, young, raw	DG	0.87	30	0.7	0.5	6	5.6		0.1		40	34	0.4	2	1301	0	0	28	4
14-060	Cashew fruit, flesh only	FA	0.82	33	0.9	0.4	6.8	6.8				7	9	0.8		19	0	0		220
14-811	Cashew nuts, kernel only, plain	GA	1	573	17.7	48.2	18.1	4.6		9.5		15	32	6.2	11	1	0	0	67	0
14-812	Cashew nuts, kernel only, roasted and salted	GA	1	611	20.5	50.9	18.8	5.6	4.3	10.1		290	35	6.2	11	1	0	0	68	0
13-209	Cassava, baked	DG	1	155	0.7	0.2	40.1	1.6		0.1		5	19	0.5		0	0	0	11	17
13-210	Cassava, boiled in unsalted water	DG	1	130	0.5	0.2	33.5	1.4		0.1		4	17	0.5		0	0	0	11	17
13-212	Cassava, frozen, raw	DG	1	140	0.6	0.2	36.3	1		0.1		9	17	0.1		0	0	0	13	18
13-208	Cassava, raw	DG	0.84	142	0.6	0.2	36.8	1.5		0.1		5	18	0.5		0	0	0	19	31
13-211	Cassava, steamed	DG	1	142	0.6	0.2	36.8	1.5		0.1		4	18	0.5		0	0	0	11	23
15-712	Casserole, bean and mixed vegetable, homemade	DR	1	42	2.7	0.7	6.6	3.4		0.11		58	20	0.62		356	0	0	58	14
15-713	Casserole, bean and root vegetable, homemade	DR	1	48	3	0.6	8.4	3.2		0.08		34	24	0.75		185	0	0	41	6
19-470	Casserole, beef, made with cook-in sauce	MR	1	137	15	6.6	4.8	2.7	0.7	2.75		302	18	1.32	12	29	0.4	1.1	20	1
19-612	Casserole, pork and apple, homemade	MR	1	100	11	2.9	7.5	4.3	0.5	0.66		176	14	0.54	3	1	0.2	0.4	2	4
19-536	Casserole, pork, made with cook-in sauce	MR	1	154	17	7.9	4	2.3	0.7	2.68		183	17	0.83	4	24	0.5	0.6	3	1
19-623	Casserole, rabbit, homemade	MR	1	97	11.4	4.8	2.2	1.1	0.6	1.37		390	16	0.6				3.8	3	1
19-484	Casserole, sausage, homemade	MR	1	165	11.9	10.9	5.2	2	1.6	3.65		443	32	0.82	4	2	0.5	0.5	7	1
15-714	Casserole, sweet potato and green banana, homemade	DR	1	181	1.2	6.5	31.2	24.6		4.09		79	19	0.52	7	438	0.1	0	6	13
15-638	Casserole, vegetable, homemade	DR	1	52	2.1	0.4	10.6	5.1	2.4	0.07		36	24	0.58	3	225	0	0	33	8
16-008	Catfish, flesh only, steamed	JA	1	119	21.4	3.7	0	0		0.5		110	18	0.6	120		0.7	3		0
16-009	Catfish, flesh only, steamed, weighed with bones	JA	0.85	101	18.2	3.1	0	0		0.4		92	15	0.5	100		0.6	2		0
16-007	Catfish, raw	JA		96	17.6	2.8	0	0		0.4		95	20	0.5	90		0.5	2		0
15-639	Cauliflower cheese, made with semi-skimmed milk, homemade	DR	1	97	5.3	5.9	6.2	3.2	1.3	3.05		104	116	0.37	10			0.5	22	20
15-710	Cauliflower cheese, made with skimmed milk, homemade	DR	1	94	5.3	5.6	6.2	3.2	1.3	2.81		105	117	0.37				0.4	23	19
15-711	Cauliflower cheese, made with whole milk, homemade	DR	1	102	5.3	6.4	6.1	3.1	1.3	3.36		104	116	0.37				0.4	23	19
15-637	Cauliflower cheese, retail	DR	1	88	4.2	5.8	5	1.9	1.6			200	119	0.57	9					
15-715	Cauliflower in white sauce, made with semi-skimmed milk, homemade	DR	1	63	2.7	3.2	6	3.3	1.4	1.8		38	58	0.35		32	0.2	0.1	36	18
15-716	Cauliflower in white sauce, made with skimmed milk, homemade	DR	1	58	2.8	2.8	6	3.3	1.4	1.46		38	60	0.36		27	0	0.3	34	20
15-717	Cauliflower in white sauce, made with whole milk, homemade	DR	1	72	2.7	4.2	6.2	3.2	1.4	2.38		39	58	0.36		43	0	0.3	34	20
15-718	Cauliflower with onions and chilli pepper, homemade	DR	1	55	1.8	3.4	4.6	3.3	2	0.34		7	23	0.46	1	1	0	0	42	27
13-513	Cauliflower, boiled in unsalted water	DG	1	29	1.9	0.9	3.5	2.4	1.9	0.2		7	19	0.45		0	0	0	48	30
13-512	Cauliflower, raw	DG	0.53	30	2.5	0.4	4.4	2.9	1.8	0.09		7	17	0.42		0	0	0	55	56
16-272	Caviare, bottled in brine, drained	JR	0.94	92	10.9	5.4	0	0		0.8		2120	10	0.5		0				0
13-585	Celeriac, boiled in unsalted water	DG	1	15	0.9	0.5	1.9	1.5				79	34	0.7		4	0	0	37	6
13-219	Celeriac, raw	DG	0.6	18	1.2	0.4	2.3	1.8				91	40	0.8		4	0	0	51	14
13-810	Celery seeds	H	1		18.1	25.3				2.2		160	1770	44.9		5	0	0	0	0
13-637	Celery, boiled in unsalted water	DG	1	5.1	0.3	0.1	0.8	0.8	0.8	0		43	23	0.03	0.616	2	0	0	4	0
13-636	Celery, raw	DG	0.24	9	0.5	0.1	1.4	1.4	1.5	0		77	41	0.06	1	3	0	0	11	1
11-819	Cereal bars, with fruit and/or nuts, no chocolate, unfortified	AM	1	354	5.6	10.7	62.9	34.3	6.2	3.85	0.24	65	51	1.81	1	0	0	0	10	2
11-818	Cereal bars, with fruit and/or nuts, with chocolate, unfortified	AM	1	436	6	18.3	66	40.7	5.1	8.43	0.05	221	73	1.92	6	0	0	0.1	10	0
11-987	Chapatis, made with fat, retail	AF	1	328	8.1	12.8	48.3	1.8				300	66	2.3				0	15	0
11-459	Chapatis, made without fat	AF	1	202	7.3	1	43.7	1.6		0.1		120	60	2.1		0	0	0	14	0
13-224	Chard, Swiss, boiled in unsalted water	DG	1	20	1.9	0.1	3.2	0.4		0		180	58	2.3		728	0	0	100	18
13-223	Chard, Swiss, raw	DG	0.88	19	1.8	0.2	2.9	0.6		0		210	51	1.8		766	0	0	165	30
11-997	Cheese and onion rolls, pastry, retail	AT	1	327	8.2	20	30.4	3	2.9	8.97		310	121	1.3	19	3	1	0.5	9	0
12-561	Cheese pudding, homemade	BV	1	170	10.6	9.3	11.7	3.1		4.95		272	224	0.78		108	0.8	1.5	12	1
17-665	Cheese sauce, made with semi-skimmed milk, homemade	WCD	1	182	8.2	12.8	9	4.2	0.7	8.01		213	247	0.19	34	152	0.1	1.1	7	1
17-773	Cheese sauce, made with skimmed milk, homemade	WCD	1	172	8.2	11.6	9.1	4.3	0.2	7.23		215	250	0.2	34	135	0.1	1.1	7	0
17-775	Cheese sauce, made with whole milk, homemade	WCD	1	197	8.2	14.6	8.9	4.1	0.2	9.12		212	246	0.19	35	168	0.1	1.2	9	1
17-666	Cheese sauce, packet mix, made up with semi-skimmed milk, homemade	WCD	1	106	5.8	5.2	9.7	5.3	0.2	3.26		382	171	0.12		41	0.1	1	10	1
17-780	Cheese sauce, packet mix, made up with skimmed milk, homemade	WCD	1	79	5.6	2.4	9.2	5.3				452	171	0.11		20	0.1	0.9	9	0
17-781	Cheese sauce, packet mix, made up with whole milk, homemade	WCD	1	108	5.5	5.7	9	5.1				450	166	0.11		56	0.1	1	9	1
12-540	Cheese spread, plain	BL	1	237	11.3	18.6	6.5	6.5	0	12.91		730	498	0	29	234	0.2	0.6	19	0
12-537	Cheese spread, plain, reduced fat	BL	1	154	15	7.2	7.9	7.3	0	4.56		750	485	0.29	29	134		2	7	0
11-824	Cheese straws/twists, retail	AM	1	510	14.1	30.3	48.3	1.6	2.5	17.54	0.31	974	233	1.15	9	184	0	0.2	35	0
12-491	Cheese, Brie, rind only	BL	1	304	16.5	26.4						569						1.3	56	
12-344	Cheese, Brie, with outer rind removed	BL	0.69	343	20.3	29.1	0	0	0	18.2		556	256	0	16	329	0.2	0.6	55	0
12-132	Cheese, Caerphilly	BL	1	375	23.2	31.3	0.1	0.1		19.6		480	550	0.7	46	350	0.2	1.1	50	0
12-345	Cheese, Camembert	BL	1	290	21.5	22.7	0	0	0	14.2		605	235	0		283	0.1	1.1	83	0
12-548	Cheese, Cheddar type, '30% less fat'	BL	1	314	27.9	22.1	0.8	0.1	0	13.8		720	840	0.2		294	0.1	1.3	56	0
12-348	Cheese, Cheddar type, half fat	BL	1	273	32.7	15.8	0	0	0	9.9		670	840	0.2		210	0.1	1.3	56	0
12-346	Cheese, Cheddar, English	BL	1	416	25.4	34.9	0.1	0.1	0	21.68		723	739	0.3	30	388	0.3	2.4	31	0
12-539	Cheese, cottage, plain	BL	1	103	9.4	6	3.1	3.1	0	3.24		250	127	0	24	67	0	0.6	22	0
12-550	Cheese, cottage, plain, reduced fat	BL	1	68	10.6	1.5	3.3	3.3	0	0.96		210	127	0	24	17	0	0.6	22	0
12-354	Cheese, Danish blue	BL	1	342	20.5	28.9	0	0	0	19.13		1220	488	0	12	291	0.2	1.3	55	0
12-152	Cheese, Derby	BL	1	402	24.2	33.9	0.1	0.1		21.2		580	680	0.4	46	377	0.3	1.4	26	0
12-494	Cheese, Dolcelatte, rind removed	BL	1	394	18	35.8	0	0	0	22.23	0.26	903	314	0	46	430			67	0
12-487	Cheese, Double Gloucester	BL	1	413	24.4	35	0.1	0.1	0	21.93		673	660	0.4	46	369	0.3	1.3	30	0
12-355	Cheese, Edam	BL	1	341	26.7	26	0	0	0	15.8		996	795	0.3	13	218	0.2	2.1	36	0
12-493	Cheese, Emmental	BL	1	399	30.2	30.9	0	0	0	20.59	0.33	187	1025	0.3	18	342	0.3	4.1	23	0
12-525	Cheese, Feta	BL	1	250	15.6	20.2	1.5	1.5	0	13.7		1000	360	0.2		226	0.5	1.1	23	0
12-357	Cheese, goats milk, full fat, soft, white rind	BL	1	320	21.1	25.8	1	1	0	17.91		601	133	0	51	333	0.5	0.5	22	0
12-358	Cheese, Gouda	BL	1	377	25.3	30.6	0	0	0	20.33		925	773	0.3		281	0.2	1.7	43	0
12-164	Cheese, Gruyere	BL	1	409	27.2	33.3	0	0		20.8		670	950	0.3		363	0.3	1.6	12	0
12-496	Cheese, Halloumi	BL	1	313	23.9	23.5	1.7	1.7	0	16.58	0.15	1200	794	0	60	322	0.2	0.5	40	0
12-604	Cheese, hard, average	BL	1	411	24.9	34.5	0.1	0.1	0	21.57		687	707	0.33	41	366	0.3	1.6	30	0
12-488	Cheese, Lancashire	BL	1	382	24.1	31.7	0.1	0.1	0	21.04	0.26	575	572	0.3	46	386	0.2	1.6	43	0
12-490	Cheese, Mascarpone	BL	1	435	4.6	44.5	4.3	4.3	0	29.48	0.35	70	161	0	14	412	0.3	0.6	11	0
12-360	Cheese, Mozzarella, fresh	BL	1	257	18.6	20.3	0	0	0	13.75		395	362	0	18	283	0.2	1.7	20	0
12-495	Cheese, Paneer	BL	1	328	26	24.5	0.9	0.9	0	15.43	0.19	19	537	0		254			25	0
12-526	Cheese, Parmesan, fresh	BL	1	415	36.2	29.7	0.9	0.9	0	19.25		660	1025	0.8	72	410	0.3	3.3	12	0
12-492	Cheese, Port Salut, St Paulin type	BL	1	333	25.5	25.7	0	0	0	18.06	0.22	699	609	0.4	24	299	0.1	2.6	36	0
12-527	Cheese, processed, plain	BL	1	297	17.8	23	5	5	0	14.32	0.2	1000	610	0.5	27	286		1.2	15	0
12-549	Cheese, processed, slices, reduced fat	BL	1	190	16.7	9.6	9.7	7.6	0	5.85		810	642	0.27	22	137		1	12	0
12-173	Cheese, processed, smoked	BL	1	303	20.5	24.5	0.2	0.2		15.1		1270	680	0.3	29	259	0.2	0.9	18	0
12-174	Cheese, Quark	BL	1	74	14.6	0	4	4		0		45	120	0	4	2	0	0.7	45	1
12-485	Cheese, Red Leicester	BL	1	403	25	33.6	0.1	0.1	0	21.1		665	723	0.3	46	340	0.3	1.2	30	0
12-175	Cheese, Red Windsor	BL	1	401	24.4	33.7	0	0		21.1		690	690	0.2	46	374	0.3	1.4	32	0
12-176	Cheese, Ricotta	BL	1	144	9.4	11	2	2		6.9		100	240	0.4		200		0.3		0
12-177	Cheese, Roquefort	BL	1	375	19.7	32.9	0	0		20.7		1670	530	0.4		297		0.4	45	0
12-178	Cheese, Sage Derby	BL	1	402	24.2	33.9	0.1	0.1		21.2		600	610	0.7	46	381	0.3	1.4	24	0
12-551	Cheese, spreadable, full fat, soft, white	BL	1	252	5.3	24.4	3	3	0	15.97		260	76	0	11	236	0.1	0.3	23	0
12-538	Cheese, spreadable, medium fat, soft, white	BL	1	153	9.8	11.2	3.5	3.5	0	7.35		270	99	0	11	163	0.1	0.4	30	0
12-541	Cheese, spreadable, soft white, low fat	BL	1	99	11.9	3.6	5	5	0	2.4		260	121	0	17	65		0.5	36	0
12-367	Cheese, Stilton, blue	BL	1	410	23.7	35	0.1	0.1	0	23.02		788	326	0.2	40	390	0.2	1.2	78	0
12-181	Cheese, Stilton, white	BL	1	362	19.9	31.3	0.1	0.1		19.6		770	250	0.3	46	343	0.2	1.3	52	0
12-489	Cheese, Wensleydale	BL	1	381	23.7	31.8	0.1	0.1	0	19.7		440	560	0.3	46	391	0.2	1.1	43	0
12-486	Cheese, White Cheshire	BL	1	380	23.4	31.8	0.1	0.1	0	21.23	0.3	492	516	0.3	41	387	0.2	0.9	35	0
12-368	Cheese, white, average	BL	1	381	23.7	31.8	0.1	0.1	0	21.1		502	544	0.3	41	389	0.2	1.6	39	0
12-395	Cheesecake, fruit, frozen	BR	1	294	4	16.2	35.2	25	1	9.44		146	56	0.46	9	105	0.2	0.5	7	6
12-542	Cheesecake, fruit, individual	BR	1	264	6.1	12.3	34.5	25.4	1.6	7.54	0.09	90	78	0.4	26			0	7	0
12-562	Cheesecake, homemade	BR	1	325	6.2	22.8	25.4	15.5	0.6	13.18		266	67	0.54		283	0.5	0.5	16	2
11-1043	Chelsea buns, homemade	AP	1	361	7.8	12.5	57.8	21	1.6	4.08		139	108	1.41				0.4	51	0
14-382	Cherries, flesh and skin, raw	FA	1	63.15	1.2	0.4	14.6	14.6	1.9	0.08		0	11.5	0.25	0	3.083	0	0	3.2	3
14-383	Cherries, flesh and skin, raw, weighed with stones	FA	0.92	58	1.1	0.4	13.4	13.4	1.7	0.07		0	11	0.23	0	3	0	0	3	3
14-335	Cherries, glace	FA	1	294	0.4	0	78.1			0		27	56	0.9		1	0	0	0	0
14-063	Cherries, stewed with sugar	FA	1	82	0.7	0.1	21	21		0		0	10	0.2	0	3	0	0	0	7
14-064	Cherries, stewed with sugar, weighed with stones	FA	0.86	71	0.6	0.1	18.1	18.1		0		0	9	0.1	0	3	0	0	0	6
14-065	Cherries, stewed without sugar	FA	1	42	0.8	0.1	10.1	10.1		0		0	11	0.2	0	3	0	0	0	7
14-066	Cherries, stewed without sugar, weighed with stones	FA	0.85	36	0.6	0.1	8.6	8.6		0		0	9	0.1	0	3	0	0	0	6
14-069	Cherries, West Indian, flesh only	FA	0.75	24	0.4	0.4	5	5				5	11	0.2		53	0	0		1720
13-811	Chervil, dried	H	1	237	23.2	3.9	37.8					83	1350	31.9		0	0	0	0	0
14-815	Chestnuts, dried	GA	1	319	3.7	5.1	69	13.2		0.9		21	87	1.7		0	0	0		0
14-813	Chestnuts, kernel only, raw	GA	1	170	2	2.7	36.6	7		0.5		11	46	0.9		0	0	0		0
14-814	Chestnuts, kernel only, raw, weighed with shells	GA	0.83	140	1.6	2.2	30.4	5.8		0.4		9	38	0.7		0	0	0		0
17-782	Chevda/chevra/chewra, homemade	SNC	1	487	18.6	31.8	35.5			4.71		114	69	3.83		79	0	0		0
18-504	Chicken breast/steak, coated, baked	MCA	1	234	17.7	11.6	15.8	1.1	0.8	1.78	0.65	466	30	0.65	3	0	0	2.8	21	0
19-560	Chicken chasseur, homemade	MR	1	78	13.5	1.5	2.3	1.1	0.2	0.25		133	11	0.6	4		0.1	0	8	1
19-663	Chicken chasseur, homemade, weighed with bone	MR	0.89	69	12	1.3	2	1	0.2	0.22		118	10	0.53	4		0.1	0	7	1
19-561	Chicken fricassee, homemade	MR	1	115	10	6.1	2.8	1.5		2.4		263	20	0.68			0.1	0	7	2
19-562	Chicken fricassee, reduced fat, homemade	MR	1	101	10.2	4.2	3.2	2		1.19		263	29	0.7			0.1	0	9	2
19-563	Chicken in white sauce, made with semi-skimmed milk	MR	1	156	17	7.7	5	2.3	0.1	3.42		89	68	0.46	20	51	0.2	0.4	8	0
19-564	Chicken in white sauce, made with whole milk	MR	1	168	17	9	5.2	2.2	0.1	4.22		91	67	0.47	20	64	0.2	0.4	8	0
18-501	Chicken pieces, coated, takeaway	MCA	1	267	18.5	14.1	17.6	0	1.3	2.32	0.47	535	28	0.65	3	0	0	1.7	8	0
18-500	Chicken portions, battered, deep fried, takeaway	MCA	1	233	24.8	12.8	4.8	0	2.9	3.07	0.39	477	20	0.85	3	28	0	0.2	4	0
19-323	Chicken satay, takeaway	MR	1	191	21.7	10.3	3	1.6	2	3.02		613	30	1.04	23	9		0	27	0
19-538	Chicken slices	MI	1	114	23.2	1.5	2	0.2	0.3	0.4		580	13	0.4	5	0	0.2	0	8	0
17-697	Chicken soup, cream of, canned, condensed, as served	WAC	1	43	1.3	2.9	3	0.7	0	0.4	0.23	250	20	0.3	2	51	0	0	0	0
19-541	Chicken wings, marinated, meat and skin, barbecued	MR	1	274	27.4	16.6	4.1	3.6	0.5	4.6		390	42	1.3	6		0.1	1	10	0
19-652	Chicken wings, marinated, meat and skin, barbecued, weighed with bone	MR	0.65	179	17.8	10.8	2.7	2.3	0.3	3		250	27	0.9	4		0.1	1	7	0
18-308	Chicken, breast, casseroled, meat and skin	MCA	1	184	26.9	8.5	0	0		2.4		60	10	0.5	8	6	0.1	0	6	0
18-309	Chicken, breast, casseroled, meat and skin, weighed with bone	MCA	0.9	165	24.2	7.6	0	0		2.1		55	9	0.4	7	5	0.1	0	5	0
18-307	Chicken, breast, casseroled, meat only	MCA	1	160	28.4	5.2	0	0	0	1.5		60	9	0.5	8	0	0.1	0	6	0
18-324	Chicken, breast, grilled with skin, meat only	MCA	1	147	29.8	3.1	0	0		0.9		60	7	0.5	6	0	0.1	0	5	0
18-323	Chicken, breast, grilled without skin, meat only	MCA	1	148	32	2.2	0	0	0	0.6	0.11	55	6	0.4	7	0	0.3	0	6	0
18-325	Chicken, breast, grilled, meat and skin	MCA	1	173	28.9	6.4	0	0		0.9		61	7	0.6	6	5	0.2	0	5	0
18-326	Chicken, breast, strips, stir-fried in corn oil	MCA	1	161	29.7	4.6	0	0	0			61	6	0.5	7	0	0.2	0	5	0
18-299	Chicken, corn-fed, raw, dark meat only	MCA	1	143	19.5	7.2	0	0		2.1	0.13	80	7	0.9	5	31	0.5	1	6	0
18-300	Chicken, corn-fed, raw, light meat only	MCA	1	118	23	2.8	0	0		0.8	0.06	90	9	0.4	5	14	0.5	0	10	0
18-301	Chicken, corn-fed, raw, meat only	MCA	1	129	21.4	4.8	0	0		1.4		85	8	0.6	5	22	0.5	0	8	0
18-302	Chicken, corn-fed, raw, skin only	MCA	1	514	10.1	52.7	0	0		15.2		50	6	0.6	5	165				0
18-343	Chicken, corn-fed, roasted, dark meat only	MCA	1	185	24	9.8	0	0		2.8		95	9	1	6	16	0.2	0	6	0
18-344	Chicken, corn-fed, roasted, light meat only	MCA	1	141	25.8	4.2	0	0		1.2		90	9	0.4	6	0	0.2	0	10	0
18-345	Chicken, corn-fed, roasted, meat only	MCA	1	164	24.9	7.2	0	0		2.1		90	9	0.7	6	8	0.2	0	8	0
18-289	Chicken, dark meat, raw	MCA	1	109	20.9	2.8	0	0	0	0.8	0.09	90	7	0.8	6	20	0.1	1	9	0
18-329	Chicken, dark meat, roasted	MCA	1	196	24.4	10.9	0	0	0	2.89	0.33	100	17	0.8	6	24	0.1	1	10	0
18-311	Chicken, drumsticks, casseroled, meat and skin	MCA	1	217	22.3	14.2	0	0	0	3.8		75	30	1.1	7	27	0.2	0	8	0
18-312	Chicken, drumsticks, casseroled, meat and skin, weighed with bone	MCA	0.65	141	14.5	9.2	0	0		2.6		50	20	0.7	5	18	0.1	0	5	0
18-310	Chicken, drumsticks, casseroled, meat only	MCA	1	185	24.3	9.7	0	0		2.6		70	30	1.3	7	21	0	0	9	0
18-335	Chicken, drumsticks, roasted, meat and skin	MCA	1	185	25.8	9.1	0	0	0	2.5		130	15	1	7	24	0.2	1	12	0
18-336	Chicken, drumsticks, roasted, meat and skin, weighed with bone	MCA	0.63	116	16.2	5.7	0	0		1.5		80	9	0.6	4	15	0.1	0	8	0
18-334	Chicken, drumsticks, roasted, meat only	MCA	1	152	26.6	5.1	0	0		1.4		170	16	0.9	7	20	0.2	1	13	0
18-314	Chicken, leg quarter, casseroled, meat and skin	MCA	1	217	22.9	13.9	0	0		3.8		70	24	0.9	6	23	0.2	0	7	0
18-315	Chicken, leg quarter, casseroled, meat and skin, weighed with bone	MCA	0.63	137	14.4	8.8	0	0		2.4		45	15	0.6	4	14	0.1	0	4	0
18-313	Chicken, leg quarter, casseroled, meat only	MCA	1	176	25	8.4	0	0		2.3		75	26	0.9	6	15	0.1	0	8	0
18-293	Chicken, leg quarter, raw, meat and skin	MCA	1	193	18.3	13.3	0	0		3.6		80	7	0.8	8	30	0.5	1	8	0
18-294	Chicken, leg quarter, raw, meat and skin, weighed with bone	MCA	0.69	133	12.6	9.2	0	0		2.5		55	5	0.5	5	21	0.4	0	5	0
18-337	Chicken, leg quarter, roasted, meat and skin	MCA	1	236	20.9	16.9	0	0		4.6		95	12	0.8	7	26	0.2	1	11	0
18-338	Chicken, leg quarter, roasted, meat and skin, weighed with bone	MCA	0.51	120	10.7	8.6	0	0		2.3		50	6	0.4	4	13	0.1	0	6	0
18-290	Chicken, light meat, raw	MCA	1	106	24	1.1	0	0	0	0.3	0.04	60	5	0.5	6	0	0.2	0	14	0
18-330	Chicken, light meat, roasted	MCA	1	153	30.2	3.6	0	0	0	1.02	0.13	60	7	0.4	7	0	0.3	0	10	0
18-488	Chicken, meat, average, raw	MCA	1	108	22.3	2.1	0	0	0	0.6		77	6	0.7	6	11	0.1	0	19	0
18-331	Chicken, meat, average, roasted	MCA	1	177	27.3	7.5	0	0	0	2.1		80	11	0.7	7	11	0.2	0	10	0
18-327	Chicken, portions, not coated, deep-fried, meat and skin	MCA	1	259	26.9	16.8	0	0		4.6		150	15	1	8	28	0.3	1	14	0
18-328	Chicken, portions, not coated, deep-fried, meat and skin, weighed with bone	MCA	0.69	179	18.6	11.6	0	0		3.2		110	10	0.7	6	19	0.2	0	10	0
18-316	Chicken, skin, casseroled	MCA	1	407	13.4	39.3	0	0		11		55	17	1			0.7			0
18-292	Chicken, skin, raw	MCA	1	474	9.7	48.3	0	0		13.6	1.35	50	8	0.6	16	64	1.9	1	4	0
18-332	Chicken, skin, roasted/grilled, dry	MCA	1	501	21.5	46.1	0	0	0	12.9		80	16	1.3			1			0
18-333	Chicken, skin, roasted/grilled, moist	MCA	1	452	17	42.6	0	0		12		80	12	1			0.6			0
19-569	Chicken, stir-fried with mushrooms and cashew nuts, homemade	MR	1	160	18.4	7	4.8	2.2	0.9	1.31		322	10	1.24	6	30	0.1	0	14	20
19-570	Chicken, stir-fried with peppers in black bean sauce, homemade	MR	1	124	19	4.2	2.7	2.4				366	20	1.34	6	18	0.1	0	7	7
19-521	Chicken, stir-fried with rice and vegetables, retail, reheated	MR	1	132	6.5	4.6	17.1	3.9					22	1.1		94		0	21	2
18-317	Chicken, thighs, casseroled, meat and skin	MCA	1	233	21.5	16.3	0	0		4.4		70	26	1	7	30	0.2	0	8	0
18-318	Chicken, thighs, casseroled, meat and skin, weighed with bone	MCA	0.83	193	17.8	13.5	0	0		3.7		60	22	0.8	6	25	0.2	0	7	0
18-319	Chicken, thighs, casseroled, meat only, diced	MCA	1	180	25.6	8.6	0	0		2.4		40	14	1	7	20	0.2	1	6	0
18-303	Chicken, whole, corn-fed, raw, meat and skin	MCA	1	218	18.8	15.9	0	0		4.6		80	8	0.6	5	55	0.5	1	7	0
18-304	Chicken, whole, corn-fed, raw, meat and skin, weighed with bone	MCA	0.65	142	12.2	10.3	0	0		3		50	5	0.3	3	36	0.3	0	4	0
18-346	Chicken, whole, corn-fed, roasted, meat and skin	MCA	1	215	24	13.2	0	0		3.8		90	10	0.8	7	16	0.3	0	7	0
18-347	Chicken, whole, corn-fed, roasted, meat and skin, weighed with bone	MCA	0.6	129	14.4	7.9	0	0		2.7		55	6	0.5	4	10	0.2	0	4	0
18-297	Chicken, whole, raw, meat and skin	MCA	1	201	19.1	13.8	0	0		3.8		70	7	0.7	8	25	0.6	0	9	0
18-298	Chicken, whole, raw, meat and skin, weighed with bone	MCA	0.65	131	12.4	9	0	0		2.5		45	4	0.4	5	16	0.4	0	6	0
18-341	Chicken, whole, roasted, meat and skin	MCA	1	218	26.3	12.5	0	0	0	3.4		80	11	0.7	7	18	0.3	0	9	0
18-342	Chicken, whole, roasted, meat and skin, weighed with bone	MCA	0.63	138	16.6	7.9	0	0		2.2		50	7	0.4	4	11	0.2	0	6	0
18-321	Chicken, wing quarter, casseroled, meat and skin	MCA	1	210	24.4	12.5	0	0		3.5		60	15	0.6	7	16	0.2	0	6	0
18-322	Chicken, wing quarter, casseroled, meat and skin, weighed with bone	MCA	0.67	141	16.3	8.4	0	0		2.3		40	10	0.4	5	11	0.1	0	4	0
18-320	Chicken, wing quarter, casseroled, meat only	MCA	1	164	26.9	6.3	0	0		1.7		65	15	0.6	7	5	0.1	0	7	0
18-295	Chicken, wing quarter, raw, meat and skin	MCA	1	193	20.3	12.4	0	0		3.5		60	6	0.6	8	17	0.6	0	11	0
18-296	Chicken, wing quarter, raw, meat and skin, weighed with bone	MCA	0.66	127	13.4	8.2	0	0		2.3		40	4	0.4	5	11	0.4	0	7	0
18-339	Chicken, wing quarter, roasted, meat and skin	MCA	1	226	24.8	14.1	0	0		3.9		100	11	0.6	7	13	0.4	0	6	0
18-340	Chicken, wing quarter, roasted, meat and skin, weighed with bone	MCA	0.53	120	13.1	7.5	0	0		2.1		55	6	0.3	4	7	0.2	0	3	0
19-469	Chicken/turkey pasties/slices, puff pastry	MI	1	289	8.1	18.5	23.9	1.2	2.9	9.17	0.18	360	36	0.68	6	0	0	0	3	
18-503	Chicken/turkey pieces, coated, baked	MCA	1	256	14.4	13.9	19.6	1.1	2.3	2.11	0.76	360	31	1.07	3	0	0	0.2	27	0
13-586	Chicory, pale variety, boiled in unsalted water	DG	1	7	0.6	0.3	2.1	0.5		0.1		1	20	0.4		17	0	0	11	1
13-225	Chicory, pale variety, raw	DG	0.8	11	0.5	0.6	2.8	0.7		0.2		1	21	0.4		20	0	0	14	5
19-478	Chilli con carne, homemade	MR	1	120	9.2	7.5	4.4	2.9		2.9		101	21	1.11	5	41	0.3	0.6	9	7
19-208	Chilli con carne, retail, reheated	MR	1	96	7.7	4.3	7.1	2.7		1.9		310	42	1.5		82		1	15	
19-527	Chilli con carne, retail, reheated, with rice	MR	1	116	5.8	2.7	18.1	1.6		1.17		188	33	0.92		49		0.6	11	
13-873	Chilli powder	H	1		13.5	14.3		7.2	34.8	2.46		4000	330	17.3		2965	0	0	28	1
17-719	Chilli sauce	WC	1	40	1.3	0.8	7.3	6.9	2.2	0		1250	17	2.8	2	95	0	0	10	8
15-719	Chilli, bean and lentil, homemade	DR	1	92	5.3	2.5	13.2	3.5		0.23		41	45	2.13			0	0	19	9
15-720	Chilli, Quorn, homemade	DR	1	83	5.3	3.6	6.9	3.5		0.39		101	25	0.76		45	0	0.1	12	10
15-640	Chilli, vegetable, homemade	DR	1	49	2.5	0.8	8.6	3.8		0.14		127	29	0.82		245	0	0	14	8
13-813	Chinese 5 spice	H	1		9.5	8.7						63	1040	25.6		23	0	0	0	0
16-011	Chital, raw	JA		90	18.1	1.9	0	0				34	110	2.1		55				0
13-887	Chives, fresh	H	1	27	3.3	0.7	1.9	1.9	2.5	0.15		3	92	1.6		435	0	0	105	58
15-721	Cho cho fritters, fried in rapeseed oil, homemade	DR	1	192	4.7	12.4	16.6	2.9	0.7	2.14		49	56	0.87		47	0.5	0.6		5
13-228	Cho cho, boiled in unsalted water	DG	1	14	0.5	0.1	2.9	2.5		0		4	13	0.3		6	0	0		11
13-227	Cho cho, raw	DG	0.86	17	0.7	0.1	3.7	3.1		0		5	16	0.4		8	0	0		15
17-658	Chocolate covered bar with caramel and cereal	SEA	1	501	5.2	25.8	66.2	46.4	1.9	16.26	0.05	161	140	4.6		16				0
17-657	Chocolate covered caramel and biscuit fingers	SEA	1	495	5	23.6	70	45.4	2.5	13.52	0.05	191	100	1.62	16	35	0.3	0.5	4	0
11-812	Chocolate covered wafer biscuit	AM	1	509	5.5	28.6	61.1	45.1	2.7	17.5	0.1	90	167	2.37	22	28	0	0	11	0
17-687	Chocolate nut spread	SC	1	549	6.2	33	60.5	59.7	3	9.34	0.13	50	130	2.2		0	0	0		0
12-518	Chocolate nut sundae	BP	1	271	2.6	15	33.5	29.9		8.94		36	65	0.36	21	203	0.3	0.4	7	1
17-659	Chocolate spread	SC	1	575	3.3	37.7	59.4	59.4	2	8.13	1.92	58	91	4.87	15	0	0	0	10	0
17-650	Chocolate, dark, with crème or mint fondant centres	SEA	1	431	3.7	16.3	71.9	62.9	4.7	9.8	0.04	6	49	0.67	8	77	0	0	1	0
17-690	Chocolate, fancy and filled	SEA	1	447	4.9	21.3	62.9	60		11.3	0.04	88	110	1.2		101	0	0	17	0
17-648	Chocolate, milk	SEA	1	519	7.3	31.1	56	56	2.3	18.71	0.1	89	226	2.05	51	70	0	2.1	9	0
17-491	Chocolate, plain	SEA	1	510	5	28	63.5	62.6		16.8	0.08	6	33	2.3	3	18	0	0	12	0
17-091	Chocolate, white	SEA	1	529	8	30.9	58.3	58.3		18.4		110	270	0.2		26	0	0	10	0
19-516	Chorizo	MI	1	395	24	32.2	2.4	1.1	1	12		1400								
11-1050	Choux buns, homemade	AP	1	395	5.3	34.1	17.9	0.9	0.8	18.23		122	53	0.8				0.9	10	0
19-519	Chow mein, beef, retail, reheated	MR	1	136	6.7	6	14.7	2.4	1.8	1.3		200		1.3		0		0		0
19-321	Chow mein, chicken, takeaway	MR	1	147	8.5	7.2	12.7	0.3	1.5	1.17		466	46	1.01		18		0	4	0
19-614	Chow mein, pork and chicken, homemade	MR	1	72	9.2	1.9	5.8	1.5		0.76		362	23	0.93		74	0.1	0.2	8	4
17-784	Chutney, apple, homemade	WCG	1	190	0.8	0.2	49.2	48.4	0.7	0		11	21	0.75	1	2	0	0	3	5
17-343	Chutney, mango, sweet	WE	1	189	0.7	0.1	48.3	45.7		0		1300	9	1.1			0	0		0
17-345	Chutney, tomato	WCG	1	128	1.2	0.2	31	28.1	1.4	0		410	14	0.6			0	0		0
17-785	Chutney, tomato, homemade	WE	1	166	1	0.2	40.8	40.2		0.02		8	25	0.68		36	0	0	10	8
17-222	Cider, dry	QC	1	36	0	0	2.6	2.6	0	0		7	8	0.5		0	0	0		0
17-223	Cider, low alcohol	QC	1	17	0	0	3.6	3.6	0	0		3	7	0.1	0	0	0	0	2	0
17-822	Cider, strong	QC	1	68	0	0	7.3	7.3	0	0		2	5	0.3		0	0	0		0
17-224	Cider, sweet	QC	1	42	0	0	4.3	4.3	0	0		7	8	0.5		0	0	0		0
13-874	Cinnamon, ground	H	1		4	1.2		2.2	53.1	0.35		10	1002	8.32		30	0	0	6	4
14-326	Citrus fruit, soft/easy peelers, flesh only	FA	0.78	41	0.7	0.2	9.6	9.6	1.5	0.04		1	25	0.09	1	18	0	0	19	42
14-348	Citrus fruit, soft/easy peelers, flesh only, weighed with peel and pips	FA	1	32	0.5	0.2	7.5	7.5	1.2	0.03		1	19	0.07	1	14	0	0	15	33
13-816	Cloves, dried	H	1		6	20.1				4.4		240	730	5.6		53	0	0	0	0
16-252	Cockles, boiled	JM	1	53	12	0.6	0	0	0	0.2		490	91	28	160	40	0	47		0
15-722	Coco fritters, fried in rapeseed oil, homemade	DR	1	322	4.7	22.5	26.1	0.9				213	55	1.15		44	0.4	0.5		7
17-002	Cocoa butter	OE	1	896	0	99.5	0	0		59		0	0	0			0	0	0	0
12-545	Cocoa powder	BH	1	312	18.5	21.7	11.5	0		12.8			130	10.5		7	0	0	38	0
12-563	Cocoa powder, made up with semi-skimmed milk	BH	1	58	3.7	2	6.7	6.5		1.27		41	118	0.22		20	0	0.8	7	1
12-564	Cocoa powder, made up with skimmed milk	BH	1	46	3.7	0.6	6.7	6.5		0.36		42	123	0.22		1	0	0.8	7	0
12-565	Cocoa powder, made up with whole milk	BH	1	74	3.6	3.9	6.6	6.3		2.44		41	118	0.22		37	0	0.8	7	1
17-786	Coconut ice, homemade	SEC	1	369	1.8	12.3	67.1	67.1		10.54		17	35	0.82	7	4	0	0.2	3	0
14-820	Coconut milk	GA	1	22	0.3	0.3	4.9	4.9		0.2		110	29	0.1		0	0	0		2
14-890	Coconut milk, reduced fat, retail	GA	1	79	0.7	7.7	2	1.1	0.1	6.35		0				0	0	0		
14-889	Coconut milk, retail	GA	1	169	1.1	16.9	3.3	2	0.4	14.64		0				0	0	0		
14-873	Coconut, desiccated	GA	1	604	5.6	62	6.4	6.4		53.4		28	23	3.6	3	0	0	0	9	0
14-816	Coconut, flesh only, fresh	GA	0.7	351	3.2	36	3.7	3.7		31.39		17	13	2.1	1	0	0	0	26	3
16-490	Cod, dried, salted, boiled	JA	0.83	138	32.5	0.9	0	0	0	0.2		400	22	0.4		2	0		0	0
16-373	Cod, flesh only, baked	JA	0.88	100	23.9	0.5	0	0	0	0.12	0.13	91	18	0.15	161	2	0	1.9	8	0
16-465	Cod, flesh only, baked, weighed with bones and skin	JA	0.89	89	21.3	0.4	0	0	0	0.11	0.12	81	16	0.13	161	2	0	1.7	7	0
16-466	Cod, flesh only, grilled	JA	0.9	106	24.6	0.8	0	0	0	0.23	0.12	128	17	0.1	276	3	0	2	9	0
16-374	Cod, flesh only, microwaved	JA	0.87	98	23.5	0.4	0	0	0	0.08	0.09	108	16	0.16	243	2	0	2.2	8	0
16-015	Cod, flesh only, poached in milk, butter and salt added	JA	1	94	20.9	1.1	0	0		0.3		110	11	0.1	120	2	0	2	14	0
16-016	Cod, flesh only, poached in milk, butter and salt added, weighed with bones and skin	JA	0.87	81	18.2	1	0	0		0.3		96	1	0.1	100	2	0	1	12	0
16-372	Cod, flesh only, raw	JA	0.9	75	17.5	0.6	0	0	0	0.16	0.08	91	12	0.1	196	2	0	1.5	7	0
16-491	Cod, flesh only, salted and smoked, raw	JA	0.99	79	18.3	0.6	0	0	0	0.1		500	9	0.1	110	2	0	1	5	0
16-467	Cod, flesh only, steamed	JA	1	98	22.8	0.8	0	0	0	0.21	0.1	127	16	0.1	256	3	0	1.9	9	0
16-468	Cod, flesh only, steamed, weighed with bones and skin	JA	0.87	86	19.9	0.7	0	0	0	0.18	0.09	110	14	0.1	223	2	0	1.6	8	0
16-369	Cod, in batter, baked	JA	1	229	12.3	11.8	19.7	2	1.5	1.71	0.67	424	32	0.51	99		0	1.7	12	0
16-427	Cod, in batter, fried in dripping, takeaway	JA	1	240	16.8	14.7	10.7	1	0.5	8.21		175	80	0.39	214		0	2.1	16	0
16-426	Cod, in batter, fried in rapeseed oil	JA	1	285	12.6	17.9	19.5	1.4	1.5	2.12		424	32	0.51	99	0	0	1.7	12	0
16-428	Cod, in batter, fried in sunflower oil, takeaway	J	1	240	16.8	14.7	19.5	1	0.5	1.72		175	80	0.39	214	0	0	2.1	16	0
16-368	Cod, in batter, fried, takeaway	JA	1	240	16.8	14.7	10.7	1	0.5	7.58	0.13	175	79	0.39	214	0	0	2.1	16	0
16-370	Cod, in breadcrumbs, baked	JA	1	204	13.7	8.3	19.8	0.9	1.9	1.33	0.5	330	41	0.54	99		0	1	7	0
17-163	Coffee and chicory essence, with water	PA	1	9	0.1	0	2.4	2.3	0	0		3	1	0			0	0		0
17-632	Coffee, cappuccino, latte	P	1	27	2	0.8	3.2	2.4	0	0.52	0	25	65	0.06	9	13	0.7	0	4	0
17-833	Coffee, infusion, average	PAC	1	2	0.2	0	0.3	0.3	0	0		0	3	0.1	0	0	0	0	0	0
17-157	Coffee, infusion, average, with semi-skimmed milk	PAC	1	7	0.6	0.2	0.7	0.7		0.1		7	19	0.1	2	3	0	0	1	0
17-155	Coffee, infusion, average, with single cream	PAC	1	14	0.4	1.2	0.3	0.3		0.7		3	9	0.1	0	21	0	0	1	0
17-156	Coffee, infusion, average, with whole milk	PAC	1	7	0.5	0.4	0.5	0.5		0.3		6	15	0.1	2	6	0	0	1	0
17-153	Coffee, infusion, strong	PAC	1	2	0.2	0	0.3	0		0		1	3	0.1	0	0	0	0	0	0
17-154	Coffee, infusion, weak	PAC	1	2	0.2	0	0.3	0		0		0	2	0	0	0	0	0	0	0
17-159	Coffee, instant, made up with water	PAC	1	0	0	0	0	0		0		0	1	0	0	0	0	0	0	0
17-161	Coffee, instant, made up with water and semi-skimmed milk	PAC	1	7	0.6	0.2	0.7	0.7		0.1		8	17	0	2	3	0	0	1	0
17-160	Coffee, instant, made up with water and whole milk	PAC	1	8	0.5	0.4	0.6	0.5		0.3		7	14	0	2	6	0	0	1	0
17-594	Coffee, Irish	PAC	1	125	0.4	8.8	2.7	2.5		5.44		4	11	0.11	6	140	0	0.1	1	0
17-158	Coffee, powder, instant	PAA	1	75	14.6	0	4.5	0	0	0		81	140	4.6	0		0	0	11	0
12-546	Coffeemate, whitener powder	BAR	1	534	2.1	34.5	57.3	9.4	0	26		400	4			33	0	0	0	0
17-175	Cola	PCA	1	41	0	0	10.9	10.9	0	0		5	6	0	0	0	0	0	0	0
17-505	Cola, diet	PCA	1	1	0	0	0	0	0	0		5	6	0	0	0	0	0	0	0
13-229	Cole leaves, dried, boiled in unsalted water	DG	1	19	1.7	0.8	1.2	0.9		0.1		85	67	2.4		13	0	0	4	0
15-635	Coleslaw, not low calorie, retail	DR	1	173	0.8	16.3	6	6	1.2	1.65	1.1	296	36	0.25	3	153	0	0.1	56	1
15-636	Coleslaw, with reduced calorie dressing, retail	DR	1	110	0.9	9.1	6.5	6.5	1.6	0.73	0.73	197	40	0.23	3				56	1
16-429	Coley, flesh only, baked	JA	1	111	24.4	1.5	0	0	0	0.27	0.34	92	10	0.37	151	5	0	4.2	6	0
16-430	Coley, flesh only, grilled	JA	1	105	27.2	1.4	0	0	0	0.25	0.32	88	10	0.35	143	5	0	4.5	7	0
16-431	Coley, flesh only, poached	JA	1	114	25	1.5	0	0	0	0.27	0.35	95	10	0.37	154	5	0	4.8	7	0
16-383	Coley, flesh only, raw	JA	0.91	82	18	1.1	0	0	0	0.2	0.25	68	7	0.27	111	4	0	3.5	5	0
16-469	Coley, flesh only, steamed	JA	1	105	23	1.4	0	0	0	0.25	0.32	87	10	0.34	142	5	0	4.4	7	0
16-501	Coley, flesh only, steamed, weighed with bones and skin	JA	0.91	95	20.9	1.3	0	0	0	0.23	0.29	79	9	0.31	39	5	0	4.4	7	0
17-729	Complan powder, original and sweet	PAA	1	438	15.6	14.7	64.8	42.8	0	6.5		190	540	7.4	79	440	4.4	2.3	180	70
17-730	Complan powder, savoury	PAA	1	439	16.1	15.6	62.5	6.2	0.2	6.62		900	420	7.4	79	440	4.4	2.3	180	70
12-566	Complan powder, savoury, made up with water	BH	1	97	3.6	3.5	13.9	1.4	0	1.47		200	93	1.64	18	98	1	0.5	40	16
12-568	Complan powder, sweet, made up with semi-skimmed milk	BH	1	132	6.1	4.5	17.8	13	0	2.26		75	212	1.63	41	112	1	1.2	46	17
12-569	Complan powder, sweet, made up with skimmed milk	BH	1	122	6.1	3.4	17.9	13.1	0	1.52		76	216	1.64	41	97	1	1.2	46	16
12-567	Complan powder, sweet, made up with water	BH	1	98	3.5	3.3	14.6	9.6	0	1.46		43	121	1.66	18	99	1	0.5	40	16
12-570	Complan powder, sweet, made up with whole milk	BH	1	145	6.1	6	17.7	12.9	0	3.21		74	212	1.64	42	126	1	1.2	45	17
15-723	Coo-coo, homemade	DR	1	99	2.4	1.8	17.7			0.64		9	9	0.36		16	0	0		1
12-501	Cooking fat, compound, not polyunsaturated	BTM	1	900	0	100	0	0	0	42.3	2.45	0	0	0	0	0	0	0	0	0
19-486	Coq au vin, homemade	MR	1	188	11	11	3.3	0.4	0.2	4.19		154	14	1.02	6	55	0.3	0.4	5	1
19-571	Coq au vin, homemade, weighed with bone	MR	0.93	150	9	9	2.7	0.3	0.2	3.42		154	14	1.02	6	45	0.3	0	4	0
13-818	Coriander leaves, dried	H	1	279	21.8	4.8	41.7					210	1250	8		1310	0	0	0	0
13-888	Coriander leaves, fresh	H	0.78	18	2.1	0.5	1.2	0.9	2.8			46	67	1.77		675	0	0	62	27
13-875	Coriander seeds	H	1		12.4	17.8			41.9	0.99		35	709	16.32		0	0	0	0	21
15-724	Corn fritters, fried in rapeseed oil, homemade	DR	1	287	5.8	15.2	32.9	4.9	2.5	2.65		144	66	0.91		42	0.4	0.5	25	9
15-725	Corn pudding, homemade	DR	1	78	4.7	2.9	8.9	5.9	1.6	0.98		43	65	0.44	21	31	0.5	0.8	26	11
17-645	Corn snacks	SN	1	526	6	30.4	60.8	5.5	1.3	2.76	2.21	909	71	0.3		39	0	0	5	0
19-572	Corned beef hash, homemade	MR	1	141	10.5	5.9	12.3	1.9	1.3	3.26		321	21	1.1	9	26	0.5	0.6	13	6
19-128	Corned beef, canned	MI	1	205	25.9	10.9	1	1	0	5.7	0.03	860	27	2.4	14	0	1.3	2	5	0
12-507	Cornetto type ice cream cone	BP	1	292	3.5	14.4	39.6	27.9	1.2	11.04	0.02	90	62	1.53	17	30		0.7	9	
19-573	Cornish pasty, homemade	MR	1	287	6.7	19.2	27.8	2.3	2.5	7.07		131	56	0.85		174	0.1	0.3	9	4
19-466	Cornish pasty, retail	MR	1	278	7	17.8	24	2.1	2.9	8.53	0.15	470	47	0.99	3	4	0	0	5	0
11-011	Cornmeal, sifted	AA	1	368	9.4	3.3	73.1					0	3	1.3		4	0	0		3
19-477	Coronation chicken, homemade	MR	1	362	16.6	31.4	3.5	3.4	0.2	3.25		122	10	0.71	7	34	0.1	0.1	9	0
19-574	Coronation chicken, reduced fat, homemade	MR	1	216	16.6	14.8	4.2	2.9	0.2	2			12	0.77			0.1	0.2		1
13-628	Courgette, boiled in unsalted water	DG	1	15	1.3	0.3	1.8	1.7	0.8	0.08		0	22	0.37	5	32.5	0	0	20.6	1
13-668	Courgette, dried	DI	1	280	23.3	3.6	41.2	39.4	9	0.9		0	485	7.5	88	582	0	0	0	0
13-414	Courgette, fried in butter	DG	1	63	2.6	4.8	2.6	2.5		3.1		1	38	1.4		83	0	0	42	15
13-232	Courgette, fried in corn oil	DG	1	63	2.6	4.8	2.6	2.5		0.6		1	38	1.4		83	0	0	42	15
13-587	Courgette, fried in rapeseed oil	DG	1	63	2.6	4.8	2.6	2.5		0.39		1	38	1.4		83	0	0	42	15
13-627	Courgette, raw	DG	0.92	16	1.3	0.2	2.3	2.2	0.5	0.05		0	27	0.42	5	33	0	0	34	5
13-629	Courgette, roasted in rapeseed oil	DG	1	39	2	1.9	3.55	3.4	0.77	0.16		0	42	0.65	7.555	50	0	0	23	6
15-726	Courgettes with eggs, homemade	DR	1	112	3.9	9.7	2.2	2		1.66		28	33	1.04		112	0.6	0.5	29	9
11-902	Couscous, plain, cooked	AT	1	178	7.2	1	37.5	1	2.2	0.18	0.03	4	20	1.02	0	0	0	0	13	0
11-901	Couscous, plain, raw	AT	1	364	12	2.1	79.2	2.3	3.7	0.3	0.05	4	28	2	0	0	0	0	28	0
16-391	Crab, brown meat, purchased cooked	JK	1	145	18.8	7.8	0	0	0	1.26	1.3	351	366	2.46	333	6	0	22.4	19	0
16-452	Crab, canned in brine, drained	JK	0.44	77	18.1	0.5	0	0	0	0.1		550	120	2.8		0	0			0
16-441	Crab, purchased cooked	JK	1	115	19.7	4.1	0	0	0	0.65		337	226	1.5	218	3	0	12.9	13	0
16-470	Crab, white and brown meat, purchased cooked, weighed with shell	JK	1	51	8.6	1.8	0	0	0	0.29	0.3	148	99	0.66	96	1	0	5.7	6	0
16-392	Crab, white meat, purchased cooked	JK	1	85	20.5	0.3	0	0	0	0.04	0.07	322	86	0.53	103	0	0	3.4	6	0
11-1134	Crackers, wholemeal, homemade	AM	1	421	9.8	10.5	76.7	0.8	5.4	3.38		161	80	2.12				0	32	0
14-073	Cranberries	FA	1	15	0.4	0.1	3.4	3.4		0		2	12	0.7		4	0	0	2	13
17-744	Cranberry fruit juice drink	PE	1	45	0	0	12.1	12.1	0	0		0				0	0	0	0	30
16-235	Crayfish, raw	JK		67	14.9	0.8	0	0		0.1		150	33	2.2	100	0	0	2	30	0
11-820	Cream crackers	AM	1	445	8.9	16.4	69.7	1.5	3.9	7.38	0.07	384	93	1.97	0	0	0	0	19	0
17-358	Cream of tartar	WY	1	239	0	0	0	0		0		0	0	0	0	0	0	0	0	0
12-342	Cream substitute, double	BJS	1	345	2.6	35.7	3.6	3.6	0.2	24.34	0.79	47	79	0.22		71	0			
12-544	Cream substitute, single	BJS	1	158	3.1	14.5	4	4		9.19	0.36	61	96	0.12		39	0			
12-337	Cream, dairy, extra thick (24% fat)	BJC	1	236	2.9	23.5	3.4	3.4	0	15.25		29	95	0.05		499	0.3	0.4	5	1
12-338	Cream, dairy, UHT, canned spray, 85% cream	BJP	1	252	1.9	24.2	7.2	7.2	0	15.2	0.15	31	54	0	11	298	0.3	0.1	6	0
12-339	Cream, dairy, UHT, half fat, canned spray	BJP	1	196	2.8	17.3	7.6	7.4	0	10.87		35	87	0	11	153	0	0.1	6	0
12-592	Cream, fresh, clotted	BJC	1	586	1.6	63.5	2.3	2.3	0	39.7		18	37	0.1		819	0.3	0.1	6	0
12-334	Cream, fresh, double, including Jersey cream	BJC	1	496	1.6	53.7	1.7	1.7	0	33.39	0.48	22	49	0.06	35	860	0.3	0.6	7	1
12-332	Cream, fresh, single	BJC	1	193	3.3	19.1	2.2	2.2	0	12.15	0.11	29	89	0		319	0.3	0.4	5	1
12-333	Cream, fresh, whipping	BJC	1	381	2	40.3	2.7	2.7	0	25.23		25	58	0		440	0.3	0.2	7	1
12-112	Cream, half, fresh	BJC	1	148	3	13.3	4.3	4.3		8.3		49	99	0.1		199	0.1	0.3	6	1
12-397	Creme caramel, retail	BR	1	104	3	1.6	20.6	18		0.89	0.01	70	94	0	33	38	0.1	0.3	8	0
17-763	Creme egg	SEA	1	425	4	15.9	71	58		9.7		63	85	0.8		56	0.6	1	12	0
12-335	Creme fraiche, full fat	BJC	1	378	2.2	40	2.4	2.1	0	27.1	0.29	22	58	0.11	8	412	0.3	0.2	3	
12-336	Creme fraiche, half fat	BJC	1	162	2.7	15	4.4	3	0	10.16		36	95	0.1	8	304	0	0.2	3	
11-822	Crispbread, rye	AM	1	284	8.6	1.4	63.4	3.4	20	0.16	0.07	264	38	2.5	0	0	0	0	29	0
11-988	Croissants	AG	1	373	8.3	19.7	43.3	5.3	3.1	9.76		330	75	1.1		166	0.1	0	47	0
11-1055	Crumble, apple, homemade	AS	1	201	1.7	6.4	35	23.4	0.8	2.09		64	24	0.44	2			0	2	7
11-1056	Crumble, fruit, homemade	AS	1	195	2	6.4	34.5	21.1		2.1		65	41	0.54				0	2	5
11-1020	Crumble, fruit, retail	AS	1	219	2.4	8.3	36	21.8	2.3	3.97		82	41	0.25	4	53	0.7	0	10	3
11-994	Crumble, fruit, wholemeal, homemade	AS	1	198	2.5	7.3	32.7	21.3		4.37		63	31	0.63	3	104	0.1	0	3	5
15-729	Crumble, vegetable, with tinned tomatoes, homemade	DR	1	174	3.1	9.6	20.1	4.9		2.31		69	38	0.95				0	14	9
15-730	Crumble, vegetable, with tinned tomatoes, wholemeal, homemade	DR	1	170	3.6	9.7	18.1	5		2.28		69	26	1.05				0	14	9
15-727	Crumble, vegetable, with white sauce, homemade	DR	1	165	4.9	7.9	19.6	4	1.9	2.7		82	89	0.6				0.3	18	12
15-728	Crumble, vegetable, with white sauce, wholemeal, homemade	DR	1	171	5.4	7.9	20.8	4.6		2.66		148	78	0.73				0.3	16	10
11-1057	Crumble, with pie filling, homemade	AS	1	207	1.9	6.6	37.2	19.4	0.7			96	39	1.05				0	2	4
11-989	Crumpets, toasted	AP	1	207	6.9	1	45.4	3.1	3.1	0.1		1029	123	1.44	1	0	0	0	9	0
12-571	Crème caramel, homemade	BR	1	157	5.1	3.3	28.7	28.7	0	1.23		64	77	0.52	29	44	0.9	1.2	9	1
13-523	Cucumber, raw, flesh and skin	DG	0.92	14	1	0.6	1.2	1.2	0.7			4	21	0.3	3	12	0	0	14	2
13-889	Cumin seeds	H	1		17.8	22.3		2.3	10.5	1.54		168	931	66.36		127	0	0	10	8
13-649	Curly kale, boiled in unsalted water	DG	1	26	2.7	1.3	1	0.9	3.5	0.24		6	231	1.11	2	350	0	0	97	25
13-234	Curly kale, raw	DG	0.85	33	3.4	1.6	1.4	1.3		0.2		43	130	1.7		525	0	0	120	110
11-1009	Currant buns, retail	AF	1	280	8	5.6	52.6	16	2.9	1.86		230	110	1.9		0	0	0	12	1
11-948	Currant buns, toasted	AP	1	311	8.9	6.2	58.4	17.8	3.2	2.07		260	122	2.11		0	0	0	13	1
14-074	Currants	FA	1	267	2.3	0.4	67.8	67.8				14	93	1.3		1	0	0	4	0
13-821	Curry leaves, fresh	H	0.83	97	7.9	1.3	13.3						820	5.1		1130	0	0	94	8
17-720	Curry paste	WC	1	253	4.7	21.3	11.3	7	6.8			1520	150	12.8			0	0		0
13-876	Curry powder	H	1	233	9.5	10.8	26.1					450	640	58.3		17	0	0	56	1
13-823	Curry powder, mixed flavours	H	1	316	13	13.9	34.7					400	460	32.3		2400	0	0	0	0
15-731	Curry, almond, homemade	DR	1	328	5.7	33.4	3.3	1.1		14.15		51	91	3.91		313	0.2	0	12	6
19-547	Curry, beef and spinach, homemade	MR	1	94	11.4	4.4	3.6	2.8		1.28		36	52	3.02	8	193	0.3	0.7	15	6
19-549	Curry, beef, homemade	MR	1	209	17.7	15.4	1.2	0.6		2.61		57	25	1.95	14	17	0.4	1.3	20	1
19-472	Curry, beef, reduced fat, homemade	MR	1	139	18.8	7.1	1.3	0.7	1	2.26		64	27	2.08	14	13	0.4	1.3	22	1
19-488	Curry, beef, retail, reheated	MR	1	137	13.5	6.6	6.3	4.5	2.4	3.1		190				0				0
19-529	Curry, beef, retail, reheated, with rice	MR	1	147	9.5	4.6	18.2	2.6	1.8	1.9		173				0				0
15-627	Curry, bhindi subji, homemade	DR	1	71	2.9	4.6	4.9	4.4	7.2	0.4		437	108	0.78		46	0	0	25	0
15-735	Curry, black gram, whole and red kidney bean, homemade	DR	1	94	4.5	5	8.4	1.2		0.36		26	36	1.61	1	18	0	0	12	2
15-736	Curry, black gram, whole, Bengali, homemade	DR	1	76	4.4	2.8	8.5	1.6		1.62		33	31	1.2		44	0	0	13	1
15-737	Curry, black gram, whole, Gujerati, homemade	DR	1	154	8.4	6.7	15.3	2.5		3.96		71	61	2.41		102	0.1	0	24	4
15-738	Curry, black-eye bean, homemade	DR	1	139	8.1	4.4	18.4	1		0.44		23	30	2.83		15	0	0	106	1
15-095	Curry, black-eye bean, Punjabi, homemade	DR	1	111	6	4	13.7	1.1		2.5			16	1.3		46	0	0	140	1
15-739	Curry, Bombay potato, homemade	DR	1	118	1.8	6.7	13.8	1.2	1.9	0.48		16	16	0.96	4	24	0	0	8	8
15-740	Curry, cabbage, masala, homemade	DR	1	83	1.7	4.9	8.1	6.4	3.2	0.33		25	52	0.66	4	32	0	0	32	19
15-741	Curry, cauliflower and potato, homemade	DR	1	60	2.6	2	6.7	2.7	2.1	0.19		13	19	0.6	1	12	0	0	24	24
15-742	Curry, chick pea dahl and spinach, with butter, homemade	DR	1	182	6.4	12	12.9	0.9		6.69		135	60	2.21		138	0.1	0	43	3
15-743	Curry, chick pea dahl and spinach, with vegetable oil, homemade	DR	1	201	6.3	14.2	12.8	0.9		0.98		44	58	2.23		163	0	0	43	3
15-641	Curry, chick pea dhal, homemade	DR	1	152	7.9	6.1	17.8	1.9		0.68		32	24	1.99		23	0	0	32	2
15-748	Curry, chick pea, UK type, homemade	DR	1	109	5.9	3.5	14.3	2.7		0.28		12	42	1.81		28	0	0	47	4
15-745	Curry, chick pea, whole and potato, homemade	DR	1	119	5.9	5.4	12.6	2.1		0.72		17	61	1.18		8	0	0	41	1
15-746	Curry, chick pea, whole and tomato, Gujerati, with butter ghee, homemade	DR	1	237	7.7	14.4	20.1	3.8		7.63		15	66	2.25		183	0.1	0	36	6
15-747	Curry, chick pea, whole and tomato, Gujerati, with vegetable oil, homemade	DR	1	238	7.7	14.7	20.1	3.8		1.03		15	66	2.27		26	0	0	36	6
15-107	Curry, chick pea, whole and tomato, Punjabi, with butter, homemade	DR	1	107	5.6	4.3	12.4	1.1		2			32	1.4		41	0	0	36	1
15-108	Curry, chick pea, whole and tomato, Punjabi, with vegetable oil, homemade	DR	1	112	5.6	4.9	12.4	1.1		0.5			32	1.4		11	0	0	36	1
15-744	Curry, chick pea, whole, Gujerati type, homemade	DR	1	183	9.7	7.6	21.8	1.2		0.59		43	89	3.96		24	0	0	39	2
19-449	Curry, chicken balti, retail	MR	1	105	10.5	5	4.8	3.5	2	0.89		258	39	0.9				0.1	14	3
19-565	Curry, chicken korma, homemade	MR	1	127	14.6	5.1	4.6	2.8	0.7	1.15		68	63	0.89	16	19	0.1	0.3	10	1
19-540	Curry, chicken tandoori, retail, reheated	MR	1	214	27.4	10.8	2	1	0.8	3.3	0.17		58	1.8	7	35	0.2	1	16	2
19-296	Curry, chicken tikka masala, retail, reheated	MIG	1	156	12.4	9.8	4.9	3.6	1.4	3.3	0.42	220	60	1.3	7	66	0.3	0.5	21	0
19-567	Curry, chicken vindaloo, homemade	MR	1	192	18.5	12.5	2.6	1.7	0.7	1.19		65	38	2.24	7	24	0.1	0	9	2
19-568	Curry, chicken vindaloo, reduced fat, homemade	MR	1	121	19.6	4.1	2.7	1.8		0.42		68	40	2.37	6	24	0.1	0	10	2
19-520	Curry, chicken, average, retail, reheated	MR	1	149	12.1	8.9	5.4	4.4	1.5	4		240								1
19-528	Curry, chicken, average, retail, reheated with rice	MR	1	154	8.5	5.8	18.2	2.4	1.3	2.34		200								1
19-322	Curry, chicken, average, takeaway	MR	1	145	11.7	9.8	2.5	1.2	2.2	2.87		356	41	2.32	7	35	0.3	0		0
19-534	Curry, chicken, made with cook-in sauce	MR	1	144	18.6	5.4	5.5	3.9	1.5	1		246	25	1.19	6	48	0.1	0	14	2
19-465	Curry, chicken, Thai green, takeaway and restaurant	MR	1	119	8.8	8.7	1.5	0.5	2.6	5.29	0.24	550	23	1.32	7	66	0.3	0.2	7	1
15-749	Curry, courgette and potato, homemade	DR	1	96	1.8	5.9	9.6	1.8		0.35		2	17	0.59		61	0	0	17	11
15-774	Curry, dudhi, kofta, homemade	DR	1	111	2.6	6.9	9.3			1.87		4	27	0.79		50	0	0	12	4
15-750	Curry, egg and potato, homemade	DR	1	138	7.5	9.3	6.5	1.5	1.1	1.58		83	43	1.79	27	81	1.5	0.9	18	4
15-752	Curry, egg, in sweet sauce, UK type, homemade	DR	1	112	6.3	7.3	5.9	3.4		1.9		67	38	1.7	22	52	1.3	0.8	15	1
15-753	Curry, egg, with butter, homemade	DR	1	135	5.4	10.6	4.7	3.4	1.4	5.56		130	39	1.18	23	160	1.1	0.7	14	2
15-754	Curry, egg, with rapeseed oil, homemade	DR	1	149	5.3	12.2	4.7	3.3	1.4	1.46		65	38	1.19	23	65	1	0.6	14	2
16-462	Curry, fish and vegetable, Bangladeshi, homemade	J	1	118	9.1	8.7	1.4	1.1						1.07				2.7		3
16-446	Curry, fish, Bangladeshi, homemade	JR		125	12.4	8	1.5	1.2	0.8	0.78				1.14		13		3.8		0
16-364	Curry, fish, homemade	JR	1	139	11.3	9.6	1.9	1.9	2.1	1.72		430	45	1.05		19	1.4	1.3	9	0
15-755	Curry, green bean, masala, homemade	DR	1	130	1.7	12.5	4.4	2.6	3.1	0.87		14	52	1.4		35	0	0	41	6
16-455	Curry, haddock, Bengali, homemade	JR	1	263	11.4	22	4.2	3.2	1.1	13.78		240	28	0.44	201	306	0.2	1.2	11	4
16-456	Curry, herring, Bengali, homemade	JR	1	327	11.4	29.6	4.2	3.2	1.1	15.89		271	57	1.08	29	306	11.5	7.8	11	4
15-756	Curry, karela, homemade	DR	1	111	1.6	9.7	4.6	3.3	1.2	1.38		2	27	1.11		53	0	0	20	64
19-591	Curry, lamb biryani, homemade	MR	1	195	7.1	9.2	20.9	2		1.79		21	33	1.12	9	11	0.1	0.3	6	2
19-592	Curry, lamb biryani, reduced fat, homemade	MR	1	150	7.4	3.7	21.9	2		1.28		20	32	1.17	7	10	0.1	0.4	7	2
19-595	Curry, lamb rogan josh, homemade	MR	1	149	14.4	9.1	3.9	3	1.8	3.58		44	43	1.93	5	102	0.2	0.9	6	3
19-599	Curry, lamb vindaloo, homemade	MR	1	199	19.8	12.9	2.7	1.8	0.9	5.06		59	55	2.75	4	24	0.3	1.3	3	2
19-535	Curry, lamb, made with cook-in sauce	MR	1	242	15.5	17.7	5.5	3.9	1.5	7.13		231	24	1.58	6	45	0.3	1.3	7	2
15-757	Curry, lentil, red/masoor dahl and mung bean dahl, homemade	DR	1	116	4.8	6.7	10.1	0.9		0.48		18	16	1.6		11	0	0	8	0
15-758	Curry, lentil, red/masoor dahl and tomato, Punjabi, homemade	DR	1	93	3.2	5.5	8.5	2.4		2.41		18	19	1.47		40	0	0	18	7
15-759	Curry, lentil, red/masoor dahl and tomato, with butter, homemade	DR	1	104	4.3	5.3	10.6	1.1		3.18		57	16	1.63		74	0.1	0	4	1
15-760	Curry, lentil, red/masoor dahl and tomato, with vegetable oil, homemade	DR	1	113	4.3	6.3	10.6	1.1		0.45		13	15	1.64		10	0	0	4	1
15-761	Curry, lentil, red/masoor dahl and vegetable, UK type, homemade	DR	1	112	5.7	3.8	14.8	2.4		0.3		12	24	2.26		145	0	0	9	12
15-125	Curry, lentil, red/masoor dahl, mung bean dahl and tomato, homemade	DR	1	92	4.4	4.3	9.7	0.8		0.5			8	1.1		9	0	0	11	1
15-762	Curry, lentil, red/masoor dahl, Punjabi, homemade	DR	1	141	7.2	4.6	19.3	3.9		0.35		55	33	2.42		36	0	0	8	1
15-763	Curry, lentil, red/masoor dahl, with butter, homemade	DR	1	161	7.6	6.6	19.3	2.2		3.93		74	26	2.59		88	0.1	0	7	1
15-764	Curry, lentil, red/masoor dahl, with vegetable oil, homemade	DR	1	173	7.6	7.9	19.2	2.2		0.57		20	25	2.6		9	0	0	7	1
15-765	Curry, lentil, whole/masoor, Gujerati, homemade	DR	1	137	6.5	5.3	17	3.1		3.63		56	24	2.26		83	0.1	0	8	3
15-766	Curry, lentil, whole/masoor, Punjabi, homemade	DR	1	148	5.7	8.3	13.9	1.4		0.58		26	25	2.34		18	0	0	5	1
15-767	Curry, mung bean dahl and spinach, homemade	DR	1	102	7.8	2.9	12.3	3		0.3		153	144	3.14		189	0	0	59	11
15-132	Curry, mung bean dahl and tomato, homemade	DR	1	95	5.6	3.6	11.2	0.8		0.4			9	1		28	0	0	25	1
15-768	Curry, mung bean dahl, Bengali, homemade	DR	1	74	4.2	3.4	7.4	0.5		2.03		43	9	0.98		54	0	0	11	0
15-769	Curry, mung bean, whole and turnip leaves, homemade	DR	1	169	4.4	14.4	6.2	0.3		7.49		99	73	3.01		617	0.1	0	70	20
15-771	Curry, mung bean, whole, Gujerati, homemade	DR	1	126	6	5.9	13.2	2.5		0.45		6	30	1.75		16	0	0	19	3
15-490	Curry, mung bean, whole, Punjabi, homemade	DR	1	74	4.2	2.8	8.8	1		1.64		231	20	1.17		47	0	0	13	1
15-776	Curry, pea and potato, homemade	DR	1	147	2.5	11	10.2	2.7	2.8	0.8		26	19	0.99		54	0	0	12	4
15-777	Curry, pigeon pea dahl and tomato, homemade	DR	1	56	2.3	2.2	7.3	1.5		0.18		10	6	0.42		9	0	0	6	1
15-778	Curry, pigeon pea dahl with tomatoes and peanuts, homemade	DR	1	121	6.9	3.3	16.9	1		0.48		11	16	1.06		8	0	0	19	2
15-779	Curry, pigeon pea dahl, with butter, homemade	DR	1	108	4.6	4.7	13.5	2.1		2.66		58	17	0.98		64	0	0	10	0
15-780	Curry, pigeon pea dahl, with vegetable oil, homemade	DR	1	116	4.6	5.5	13.5	2.1		0.42		22	17	0.98		11	0	0	10	0
15-781	Curry, potato and pea, homemade	DR	1	92	2.7	3.7	13	3.7	3.1	0.28		30	32	1.25	4	42	0	0	16	7
15-782	Curry, potato, Gujerati, homemade	DR	1	94	1.5	5.4	11.8	2.1	1.4	0.38		22	16	0.91	3	26	0	0	12	7
15-783	Curry, potato, Punjabi, homemade	DR	1	94	1.8	4	13.8	2.4	2	2.45		49	17	0.95	5	75	0	0	15	10
16-457	Curry, prawn and mushroom, homemade	J	1	164	5.7	14.3	2.7	1.7	1.1	1.01		73	26	0.91	9	18	0	0.3	16	3
16-365	Curry, Prawn bhuna, takeaway	JR	1	120	8.6	8.7	1.8	1.2	2.5	1.4	0.67	321	98	4.39	34	55	0	0.4	4	2
16-366	Curry, Prawn madras, takeaway	JR	1	115	7.8	8.3	2.5	1.2	2.4	1.4	0.68	301	96	4.07		53	0	0		
16-333	Curry, prawn, takeaway	JR	1	118	8.2	8.5	2.3	1.4	2.5	1.4		311	97	4.23	34	54	0	0.4	4	2
15-784	Curry, red kidney and mung bean, whole, homemade	DR	1	153	3.9	12.1	7.6	0.4		3.04		37	17	1.05		51	0	0	11	0
15-785	Curry, red kidney bean, Gujerati, homemade	DR	1	107	4	6.1	9.7	2.3		0.43		4	24	1.45		4	0	0	12	3
15-146	Curry, red kidney bean, Punjabi, homemade	DR	1	106	4.7	5.6	10.1	1.2		0.6			22	1.4		25	0	0	23	2
15-787	Curry, spinach and potato, masala, homemade	DR	1	110	2.2	8.2	7.4	4.9		0.57		35	61	1.05	5	331	0	0	20	6
15-634	Curry, Thai, stir-fry vegetable, takeaway and restaurant	DR	1	101	3.8	8.2	3.3	1.6	3.1	3.97	0.3	570	28	1.66	15	89	0	0	3	3
15-788	Curry, tinda gourd and potato, homemade	DR	1	74	1.6	3.9	8.5	3.5		0.56		43	23	0.71		34	0	0		9
15-789	Curry, vegetable, frozen mixed vegetables, homemade	DR	1	90	2.5	6.1	7.2	2.9		0.4		25	32	1.05	2	249	0	0	31	9
15-790	Curry, vegetable, in sweet sauce, UK type, homemade	DR	1	51	1.3	2.1	7.3	3.9		0.51		9	20	0.83		221	0	0	15	9
15-791	Curry, vegetable, Islami, homemade	DR	1	81	2.2	4.6	8.4	4		0.31		27	31	1.21	3	36	0	0	20	12
15-792	Curry, vegetable, Pakistani, homemade	DR	1	64	2.3	2.6	9.2	3.9		0.9		23	36	1.47		413	0	0	13	8
15-619	Curry, vegetable, ready meal, without rice, cooked	DR	1	94	2.1	6	8.4	3.4	1.8	1.89	0.32	200	41	0.83	3	112	0	0	56	0
15-892	Curry, vegetable, retail, with rice	DR	1	125	3	4.1	20.2	1.9	1.5	1.16	0.18	177	30	0.51	2	60	0	0	33	0
15-793	Curry, vegetable, West Indian, homemade	DR	1	60	2.4	4	4.1	2.1		0.37		54	118	1.97		218	0	0	37	9
15-794	Curry, vegetable, with yogurt, UK type, homemade	DR	1	64	2.2	4	4.7	4		0.39		15	44	0.84		302	0	0	19	12
14-075	Custard apple/Bullock's heart, flesh only	FA	0.56	70	1.5	0.4	16.1	14.9				5	24	0.6		5	0	0		21
11-1138	Custard powder	AA	1	354	0.6	0.7	92	0		0.1		378	2	0.1	0	0	0	0	2	0
12-572	Custard, confectioners'	BR	1	153	6.6	3.8	24.8	19	0.3	1.52		74	114	0.63	37	48	0.8	1.3	15	1
12-573	Custard, egg	BR	1	95	5.9	3.4	10.9	10.9	0	1.57		73	130	0.37	40	45	0.6	1.3	12	1
12-519	Custard, made up with semi-skimmed milk	BR	1	95	4	2	16.4	11.2	0	1.24		67	140	0.11	35	23	0	0.9	8	1
12-574	Custard, made up with skimmed milk	BR	1	81	4	0.3	16.5	11.3	0	0.16		69	145	0.12	27	1	0	0.9	8	1
12-575	Custard, made up with whole milk	BR	1	114	4	4.2	16.3	11.1	0	2.64		67	140	0.11	28	44	0	1	7	1
12-543	Custard, ready to eat, canned and tetra-pak	BR	1	98	2.7	2.9	16.3	12.8	0	1.89	0.01	41	91	0.05	26	99	0	0.2	2	0
16-254	Cuttlefish, raw	JM	0.79	71	16.1	0.7	0	0		0.2		370	59	3.4		0	0	2	13	0
16-038	Dab, raw	JA		74	15.7	1.2	0	0				77	24	0.3	30			2	5	0
13-484	Dahl, mixed, homemade	DB	1	60	4.9	0.7	9.1	0.5	3.1	0.08		237	21	0.72		12	0	0	62	0
15-511	Dal Dhokari, homemade	DR	1	123	5.6	3.3	19.2	1.2		0.51		342	34	2		4	0	0	15	1
14-077	Damsons, flesh and skin, raw	FA	1	38	0.5	0	9.6	9.6		0		2	24	0.4		49	0	0	3	5
14-078	Damsons, flesh and skin, raw, weighed with stones	FA	0.9	34	0.5	0	8.6	8.6		0		2	22	0.4		44	0	0	3	5
14-079	Damsons, stewed with sugar	FA	1	74	0.4	0	19.3	19.3		0		1	19	0.3		40	0	0	0	3
14-080	Damsons, stewed with sugar, weighed with stones	FA	0.92	68	0.4	0	17.6	17.6		0		1	17	0.3		37	0	0	0	3
14-081	Damsons, stewed without sugar	FA	1	34	0.5	0	8.7	8.7		0		1	21	0.4		44	0	0	0	3
14-082	Damsons, stewed without sugar, weighed with stones	FA	0.91	31	0.4	0	7.9	7.9		0		1	19	0.3		41	0	0	0	3
14-394	Dates, dried, flesh and skin	FA	1	235	2.4	0.6	58.7	58	7.5	0.3		11	68	2.21	17	2	0	0	13	0
14-399	Dates, dried, flesh and skin, weighed with stones	FA	0.84	197	2	0.5	49.3	48.7	6.3	0.25		9	57	1.86	15	1	0	0	11	0
14-083	Dates, raw, flesh and skin	FA	1	124	1.5	0.1	31.3	31.3		0		7	24	0.3		3	0	0	25	14
14-084	Dates, raw, flesh and skin, weighed with stones	FA	0.86	107	1.3	0.1	26.9	26.9		0		6	21	0.3		3	0	0	21	12
12-398	Desserts, dairy, chocolate	BR	1	214	4.3	10.7	26.7	24	0	6.26	0.06	74	135	0.44	26	92	0	0.6	1	0
19-576	Devilled kidneys, homemade	MR	1	129	13.7	7.7	1.4	1.5	0.3	3.09		189	31	4.5		140		10.2	9	5
13-826	Dill seeds	H	1		16	14.5				0.7		20	1520	16.3		5	0	0	0	0
13-825	Dill, dried	H	1	253	19.9	4.4	42.2	37.6				210	1780	48.8		5545	0	0	0	0
13-824	Dill, fresh	H	1	25	3.7	0.8	0.9	0.8				26	340	3.2		1015	0	0	36	86
17-299	Dips, sour-cream based, assorted flavours	WCG	1	360	2.9	37	4	2				330	72	0.4				0		
17-677	Dips, sour-cream based, reduced fat	WCG	1	180	3.9	15.2	7.3	3.4	0.1	4.4		150	97	0.54				0		
19-526	Doner kebab in pitta bread with salad	MR	1	248	14.1	16	12.5	1.1	0.9	7.54			49	1.5	2	3	0.3	1	25	0
19-539	Doner kebabs, meat only	MR	1	377	23.5	31.4	0	0	0	14.98	0.45		23	2.1	4	0	0.6	2	7	0
15-513	Dosa, filling, vegetable, homemade	DR	1	97	1.8	6.3	10.2	4.1		0.74		446	24	1.03	4	54	0	0	15	7
11-850	Doughnuts, ring, iced	AP	1	413	5.8	25.7	42.3	16.2	2.7	14.14	0.12	326	55	1	0	0		0	17	0
11-849	Doughnuts, with jam	AP	1	321	5.4	13.1	48.4	20.3	1.7	4.96	0.22	404	72	1.15	15	0		0.1	21	
16-039	Dover sole, raw	JA		89	18.1	1.8	0	0				100	29	0.8		0	0			0
17-715	Dressing, blue cheese	WCG	1	368	2	35.9	9.8	7.7	1.3	6.59	3.4	840	58	0.6	6		0.2	0	5	0
17-701	Dressing, French	WCG	1	335	0.3	32.2	11.7	6.7	0.5			600				0	0	0	0	0
17-716	Dressing, French, fat free	WCG	1	33	0.1	0	8.7	8.6	0.5	0		1190				0	0	0	0	0
17-787	Dressing, French, homemade	WC	1	680	0.1	74.9	0.2	0.2	0	10.73		1	1	0.33			0	0	0	0
17-788	Dressing, oil and lemon, homemade	WC	1	652	0.1	72.4	3.4	3.4	0.1	4.79		0	5	0.17		1	0	0	3	9
17-717	Dressing, thousand island	WCG	1	210	0.7	16.4	15.9	13.4	0.4	2.04	1.44	470	24	0.3	5		0.1	0	4	0
17-789	Dressing, yogurt, homemade	WC	1	72	5.3	2.7	7.1	7	0.1	1.73		73	187	0.34	57	31	0	0.2	20	4
14-087	Dried mixed fruit	FA	1	268	2.3	0.4	68.1	68.1				48	73	2.2		1	0	0	15	0
17-790	Drinking chocolate powder, made up with semi-skimmed milk	PAA	1	74	3.7	2	10.9	10.7		1.26		58	114	0.31	42		0	0.7	7	1
17-791	Drinking chocolate powder, made up with skimmed milk	PAA	1	62	3.7	0.7	10.9	10.8		0.4		59	118	0.31	41		0	0.7	7	0
17-792	Drinking chocolate powder, made up with whole milk	PAA	1	89	3.6	3.8	10.8	10.6		2.38		57	113	0.31	42		0	0.8	6	1
17-498	Drinking chocolate, powder	PAA	1	377	6.4	5.8	79.7	77.7		3.41	0.02	228	39	3.5	165		0	0	7	0
17-499	Drinking chocolate, powder, reduced fat	PAA	1	354	6.4	2.3	82.1	82.1		1.35		228	39	3.5	165		0	0	7	0
17-487	Dripping, beef	OF	1	891	0	99	0	0	0	50.62	0.44	5	1	0.2	5		0	0	0	0
13-237	Drumstick leaves, boiled in unsalted water	DG	1	70	6.6	1	11.2					9	280	2.7		890	0	0	220	37
13-236	Drumstick leaves, raw	DG	0.61	72	7.4	1.5	9.2					4	300	3.6		1470	0	0	370	165
13-239	Drumstick pods, boiled in unsalted water	DG	1	36	2.1	0.2	6.1			0		43	20	0.5		7	0	0		
13-238	Drumstick pods, raw	DG	0.63	37	2.1	0.2	7.2			0		42	30	0.4		7	0	0		160
19-578	Duck a l'orange, excluding fat and skin, homemade	MR	1	122	11.2	6.5	4	1		2.62		257	9	1.25				1.3	6	3
19-579	Duck a l'orange, including fat and skin, homemade	MR	1	236	9.8	20	3.7	0.9		6.54		240	14	0.89				0.9	9	2
19-580	Duck with pineapple, homemade	MR	1	313	13.8	25.5	6.7	4.9		7.62		264	23	1.92				1.3	12	2
18-490	Duck, crispy, chinese style, meat and skin	MCC	1	331	27.9	24.2	0.3	0	0	7.2		453	22	3.98		9	1	2.8	15	0
18-489	Duck, meat only, raw	MCC	1	137	19.7	6.5	0	0	0	2	0.09	110	12	2.4		24		3	25	0
18-495	Duck, raw, meat only, weighed with fat, skin and bone	MCC	0.28	38	5.5	1.8	0	0		0.6		31	3	0.7		7		1	7	0
18-371	Duck, raw, meat, fat and skin	MCC	1	388	13.1	37.3	0	0		10.7		73	8	1.3		51		2	7	0
18-372	Duck, roasted, meat only	MCC	1	195	25.3	10.4	0	0	0	3.3	0.11	96	13	2.7				3	10	0
18-373	Duck, roasted, meat only, weighed with fat, skin and bone	MCC	0.21	41	5.3	2.2	0	0		0.7		20	3	0.6				1	2	0
18-374	Duck, roasted, meat, fat and skin	MCC	1	423	20	38.1	0	0	0	11.4		87	22	1.7				2	15	0
11-962	Dumplings, homemade	AT	1	211	2.7	11.7	25.4	0.2	1.2	6.63		138	41	0.57	1	9	0	0	2	0
14-088	Durian, flesh only	FA	0.22	136	2.4	1.4	28.4	23.2				1	14	0.9		2	0	0		41
11-838	Eccles cakes, retail	AN	1	365	4.4	18.3	48.8	34	3.6	9.4	0.28	221	75	1.52	8	64	0.8	0	3	0
16-036	Eel, conger, flesh only, grilled	JA	1	137	21.7	5.5	0	0				60	85	1.5				4		0
16-037	Eel, conger, flesh only, grilled, weighed with bones and skin	JA	0.52	71	11.3	2.9	0	0				31	44	0.8				2		0
16-035	Eel, conger, flesh only, raw	JA		114	18.1	4.6	0	0				50	71	1.3				3		0
16-173	Eel, yellow, raw	JC	0.67	168	16.6	11.3	0	0		2.9		89	19	1.2	80	1200	4.9	1	12	0
12-950	Egg fu yung	CDE	1	229	10.2	19.3	2.5	1.9		2.47		251	58	1.87		81	1.8	1.6	33	2
17-793	Egg nog, homemade	QI	1	98	4	2.3	9.6	9.6	0	1.08		50	94	0.23	28	30	0.4	0.9	12	2
12-945	Eggs, chicken, scrambled, with semi-skimmed milk	CD	1	237	11	21.2	0.7	0.7	0.1	10.82		253	58	1.46	51	282	2.8	2.4	28	0
12-941	Eggs, chicken, white, boiled	CA	1	52	13	0	0	0	0	0		151	8	0.05	4	0	0	0.5	4	0
12-960	Eggs, chicken, white, dried	CA	1	327	81.7	0	0	0	0	0		1399	45	0.08	30	0	0	2.5	76	0
12-938	Eggs, chicken, white, raw	CA	1	43	10.8	0	0	0	0	0	0	185	6	0.01	4	0	0	0.3	10	0
12-940	Eggs, chicken, whole, boiled	CA	1	143	14.1	9.6	0	0	0	2.7	0.14	150	55	1.97	52	120	3.2	2	30	0
12-961	Eggs, chicken, whole, dried	CA	1	507	48.6	34.7	0	0	0	9.73		593	178	6.64	193	486	12.2	10.4	181	0
12-944	Eggs, chicken, whole, fried in sunflower oil	CA	1	200	14.7	15.7	0	0	0	3.35	0.14	172	53	2.03	58	190	1.9	1	25	0
12-962	Eggs, chicken, whole, fried, without fat	CA	1	167	16	11.4	0	0	0	3.2		195	59	2.18	64	160	4	3.4	42	0
12-943	Eggs, chicken, whole, poached	CA	1	149	13.3	10.6	0	0	0	3	0.15	121	50	1.93	54	150	2.9	1.8	49	0
12-937	Eggs, chicken, whole, raw	CA	1	131	12.6	9	0	0	0	2.52	0.13	154	46	1.72	50	126	3.2	2.7	47	0
12-963	Eggs, chicken, whole, scrambled, without milk	CA	1	152	14.6	10.4	0	0	0	2.92		178	54	2	58	146	3.7	3.1	38	0
12-942	Eggs, chicken, yolk, boiled	CA	1	360	16.7	32.6	0	0	0	9.21	0.47	52	147	6.21	137	410	12.6	7.2	101	0
12-939	Eggs, chicken, yolk, raw	CA	1	347	16.4	31.3	0	0	0	8.81	0.45	52	149	6.24	130	447	12.8	8.2	122	0
12-814	Eggs, duck, boiled and salted	CA	1	198	14.6	15.5	0	0		3.8		1690	99	3.2				3.5	28	0
12-920	Eggs, duck, whole, raw	CA	1	163	14.3	11.8	0	0		2.9	0.2	120	63	2.9		560	5	5.4	80	0
12-815	Eggs, quail, whole, raw	CA	1	151	12.9	11.1	0	0		3.1	0.16		64	3.7						0
12-816	Eggs, turkey, whole, raw	CA	1	165	13.7	12.2	0	0		3.7			99	4.1						0
14-089	Elderberries, whole fruit	FA	1	35	0.7	0.5	7.4	7.4				1	37	1.6		60	0	0	17	27
19-586	Enchiladas, beef, homemade	MR	1	153	9.6	8.2	11.1	2.7	0.5	3.49		194	63	1.15	5	48	0.2	0.6	10	6
13-240	Endive, raw	DG	0.63	13	1.8	0.2	1	1		0.1		10	44	2.8		73	0	0	140	12
17-672	Energy drink, carbonated	PCA	1	42	0	0	11.1	11.1	0	0		60					0			
19-131	Faggots in gravy, retail, reheated	MR	1	148	8.2	7.5	12.6	1.7		2.5	0.17	540	32	1.7		1110	0.5	6	19	0
19-464	Fajita, chicken, meat only, takeaway and restaurant	MR	1	125	16.8	6.3	0.3	0	0.8	2.12	0.23	334	37	2.85	18	31	0.3	0.2		7
15-795	Falafel, fried in rapeseed oil, homemade	DR	1	183	6.4	11.2	15.9	2.7		0.74		67	85	2.89		39	0	0	33	11
12-497	Fat spread, low fat (26-39%), not polyunsaturated, including dairy type	OA	1	354	0.2	39	0.7	0.4	0	9.76	1.61	692	12	0.02	15	893	3	0.1	1	0
12-498	Fat spread, low fat (26-39%), not polyunsaturated, with olive oil	OA	1	353	0.1	38.9	0.5	0.5	0	8.9	1.43	488	9	0.04		892	4.5	0	0	0
12-499	Fat spread, low fat (26-39%), polyunsaturated	OA	1	339	0	36.9	1.8	1.3	0	8.55	2.02	482	4	0.01		962	8.4	0	0	0
12-504	Fat spread, reduced fat (41-62%), not polyunsaturated	OA	1	552	0.4	60.6	1.3	1.3	0	15.61	3.18	689	14	0.03				0	0	0
12-505	Fat spread, reduced fat (41-62%), not polyunsaturated, with olive oil	OA	1	537	0.2	59.1	1.1	1.1	0	13.22	2.12	551	7	0.04		817	4.2	0	0	0
12-503	Fat spread, reduced fat (41-62%), polyunsaturated	OA	1	533	0	59.2	0	0	0	13.21	2.8	600	3	0.02		683	5.8			0
12-506	Fat spread, reduced fat (62-75%), not polyunsaturated	OA	1	660	0.3	73.2	0	0	0	24.35	3.04	747	10	0.02				0.1	1	0
17-710	Fat spread, reduced fat (62-75%), polyunsaturated	OA	1	620	0.4	68.5	0.6	0.6	0	15	6	600		0		800	7.5		0	0
14-090	Feijoa, flesh only	FA	0.51	47	0.9	0.5	10.3	10				3	5	0.1		5	0	0		29
13-827	Fennel seeds	H	1		15.8	14.9				0.5		88	1200	12.3		13	0	0	0	0
13-542	Fennel, Florence, boiled in unsalted water	DG	1	11	0.9	0.2	1.5	1.4		0		11	20	0.2		10	0	0	26	2
13-241	Fennel, Florence, raw	DG	0.8	12	0.9	0.2	1.8	1.7		0		11	24	0.3		23	0	0	42	5
13-243	Fenugreek leaves, raw	DG	0.44	35	4.6	0.2	4.8					76	140	8.8		893	0	0		91
13-828	Fenugreek seeds	H	1		23.8	7.4				1.1		43	130	23.3		17	0	0	71	0
11-805	Fig Rolls	AM	1	363	4.2	10.6	66.8	43.8	3.9	4.76	0.23	273	125	2		0	0	0	6	0
14-093	Figs, dried, stewed with sugar	FA	1	143	1.9	0.8	34.3	34.3				32	130	2.2		5	0	0	0	0
14-094	Figs, dried, stewed without sugar	FA	1	126	2	0.9	29.4	29.4				34	140	2.3		6	0	0	0	0
14-395	Figs, ready-to-eat, semi-dried	FA	0.99	186	3.1	1.2	43.3	43.3	10	0.13	0.38	111	191	1.44	2	10	0	0	3	1
14-092	Figs, whole fruit, dried	FA	1	227	3.6	1.6	52.9	52.9				62	250	4.2		11	0	0	9	1
14-091	Figs, whole green fruit, raw	FA	0.98	43	1.3	0.3	9.5	9.5		0.1		3	38	0.3		25	0	0		2
16-279	Fish balls, steamed	JR	1	74	11.8	0.5	5.5	0				750	26	0.2				1	4	0
16-444	Fish fingers, cod, fried in rapeseed oil	JR	1	240	13	12.6	19.9	1.3	1.8	1.41		287	29	0.52	106	1	0	1.4	8	0
16-445	Fish fingers, cod, fried in sunflower oil	JR	1	240	13	12.6	19.9	1.3	1.8	1.6		287	29	0.52	106	1	0	1.4	8	0
16-405	Fish fingers, cod, grilled/baked	JR	1	223	14.3	9.2	22	1.5	2	1.19	0.42	317	32	0.57	117	1	0	1.5	9	0
16-371	Fish fingers, pollock, grilled	JR	1	213	13.9	9.2	20	1.3	2	1.23	0.5	401	23	0.54	47	0	0	0.3	32	0
16-406	Fish fingers, salmon, grilled/baked	JR	1	247	17.2	11.2	20.7	1.1	2	1.07	0.93	288	14	0.75	7	7	4.5	2.3	15	0
16-450	Fish paste	JR	1	170	15.3	10.5	3.7	0.5	2.6			430	280		310	19				0
16-458	Fishcakes, cod, homemade	JR	1	235	11.3	14.7	15.2	0.7	0.7	1.31		92	27	0.7		21	0.5	1.1	15	3
16-408	Fishcakes, salmon, coated in breadcrumbs, baked	JR	1	245	11.4	13.7	20.4	1.6	1.7	2	1.74	322	42	0.77	6	2	5.7	1.6	14	0
16-459	Fishcakes, salmon, homemade	JR	1	287	11.4	20.5	15.2	0.7		2.41		74	26	0.77		27	3.5	1.1	15	3
16-407	Fishcakes, white fish, coated in breadcrumbs, baked	JA	1	206	9.3	9.4	22.6	1.8	1.7	1	0.55	356	51	0.76	58	1	0	1.4	6	0
11-1066	Flan case, pastry, homemade	AS	1	527	7	30.9	58.9	11.9	2.3	10.12		284	75	1.75				0.8	11	0
11-1067	Flan case, sponge, homemade	AS	1	293	9.6	5.6	54.4	34.6	1	1.58		92	54	1.55	29	74	1.9	1.6	16	0
15-796	Flan, cheese and mushroom, homemade	DR	1	282	10.8	19.9	16	2.2	1.8	8.94		257	215	0.85	28	103	0.7	1.3	16	1
15-797	Flan, cheese and mushroom, wholemeal, homemade	DR	1	272	11.3	18.1	17.1	2.3	2.7	10.46		256	195	1.03	32	217	0.8	1.3	21	1
15-798	Flan, cheese, onion and potato, homemade	DR	1	355	13	26.2	18	1	1.8	13.33		387	340	0.57				1	19	3
15-799	Flan, cheese, onion and potato, wholemeal, homemade	DR	1	345	13.6	24.3	19.1	1	2.7	14.82		386	321	0.75				1	23	2
15-800	Flan, lentil and tomato, homemade	DR	1	169	7.4	5.7	23.6	2.5		2.14		73	75	1.99				0.1	12	5
15-801	Flan, lentil and tomato, wholemeal, homemade	DR	1	165	7.7	5.8	22	2.6		2.12		73	66	2.06				0.1	13	5
11-1069	Flan, pastry, with fruit, homemade	AS	1	105	1.2	3.5	18.3	11.2		1.14		35	21	0.42				0.1	8	12
15-802	Flan, spinach, homemade	DR	1	211	8.6	14.7	13.4	1.8		5.29		183	176	1.16		477	0.4	0.6	31	3
15-803	Flan, spinach, wholemeal, homemade	DR	1	206	9	13.4	11.3	1.9		6.35		183	163	1.29	20	555	0.4	0.7	34	2
11-1070	Flan, sponge, with fruit, homemade	AS	1	101	2.3	1.2	21.5	15.8		0.34		22	22	0.62		18	0.4	0.3	9	10
15-804	Flan, vegetable, homemade	DR	1	229	5.3	15.6	18.2	2.7	2.5	6.68		157	118	0.6	7	343	0	0.3	13	8
15-805	Flan, vegetable, wholemeal, homemade	DR	1	191	5.4	11.9	16.7	2.7	3.1	7.26		142	96	0.69	11	441	0.1	0.3	13	8
11-1071	Flapjacks, homemade	AM	1	464	4.4	24	61.6	34.5	3.1	7.45		271	36	2.09				0	6	0
11-814	Flapjacks, retail	AM	1	434	5.1	22.8	55.7	29.2	5.2	10.25	0.42	194	52	1.88	0	86	0	0	8	0
11-1128	Flapjacks, retail, chocolate covered	AM	1	441	5.3	23.5	55.7	31.3	5	10.92		186	66	1.89	4	85	0	0.2	8	0
16-041	Flounder, flesh only, steamed	JA	1	101	20.3	2.2	0	0		0.4		120	34	0.5	31		0	1	14	0
16-042	Flounder, flesh only, steamed, weighed with bones and skin	JA	0.56	57	11.4	1.2	0	0		0.2		64	19	0.3	17		0	1	8	0
16-040	Flounder, raw	JA		82	16.4	1.8	0	0		0.4		92	27	0.4	25		0	1	11	0
11-895	Flour, chapati, brown	AA	1	332	10.3	1.9	73	1.1	7.9	0.29	0.05	14	54	4.63	0	0	0	0	28	0
11-894	Flour, chapati, white	AA	1	345	9.7	1.4	78.3	0.6	3.6	0.35	0.01	2	60	1.79	0	0	0	0	14	0
11-1045	Flour, corn	AA	1	354	0.6	0.7	92	0		0.1		11	2	0.1	0	0	0	0	2	0
11-899	Flour, gari (cassava flour)	AA	1	361	0.7	0.2	95.1	0	4.6	0.04	0.01	4	41	2.02	0	0	0	0	38	0
11-896	Flour, gram	AA	1	353	22.7	5.4	57	2.3	10.1	0.61	0.15	2	58	2.63	0	5	0	0	193	0
11-016	Flour, millet, foxtail	AA	1	354	5.8	1.7	75.4					21	40			0	0	0		0
11-021	Flour, rice	AA	1	366	6.4	0.8	80.1					5	24	1.9		0	0	0		0
11-897	Flour, rye	AA	1	319	7.3	1.6	73.5	1.5	14.1	0.22	0.07	2	33	2.43	0	0	0	0	60	0
11-898	Flour, soya	AA	1	409	34.3	22.4	18.7	6.4	18	2.74	1.43	1	182	8.42	0	0	0	0	245	0
11-887	Flour, wheat, bread/strong, white	AA	1	353	11.3	1.2	79.2	0.5	3.3	0.31	0.01	2	134	1.92	0	0	0	0	16	0
11-892	Flour, wheat, brown	AA	1	339	12.2	2	72.5	1	7.7	0.29	0.05	2	28	2.38	0	0	0	0	44	0
11-893	Flour, wheat, brown, bread/strong	AA	1	341	13.4	1.9	72	1	6			2	52	2.3	0	0	0	0	29	0
11-886	Flour, wheat, white, plain, soft	AA	1	352	9.1	1.4	80.9	0.6	4	0.44	0	2	96	1.94	0	0	0	0	16	0
11-888	Flour, wheat, white, self raising	AA	1	348	8.9	1.5	79.6	0.6	4	0.39	0.01	342	280	1.74	0	0	0	0	18	0
11-889	Flour, wheat, wholemeal	AA	1	327	11.6	2	69.9	1.4	10.1	0.29	0.06	2	32	2.47	0	0	0	0	27	0
11-890	Flour, wheat, wholemeal, bread/strong	AA	1	327	14.2	2.2	66.7	1.1	10			3	32	3.07	0	0	0	0	34	0
11-891	Flour, wheat, wholemeal, self raising	AA	1	359	10.8	1.9	69.3	1.1				391	333	2.81	0	0	0	0	30	0
16-043	Flying fish, raw	JA	0.6	86	21	0.3	0	0				79	61	0.8		0	0	1	3	0
19-495	Frankfurter	MI	1	287	13.6	25.4	1.1	1.1	0.1	9.2	0.24	730	12	1.1	18	0		1	3	
19-581	Frankfurter with bun	MI	1	264	10.7	9.8	35.6	2.1	1.8	3.32		504	130	1.37	8	0		0.3	19	
19-582	Frankfurter with bun, ketchup, fried onions and mustard	MI	1	194	6.8	7.4	26.5	6.7	2	2.08		472	89	1.04	5	8		0.2	13	
12-534	Fromage frais, fruit, children's, fortified	BNS	1	99	5.8	2.9	13.2	11.8	0.2	1.9		60	140	0.06	17	82		0.5	15	0
12-372	Fromage frais, virtually fat free, fruit	BN	1	50	6.8	0.2	5.6	4.9	0.7	0.1		33	87	0.1		3	0	1.4	15	0
12-528	Fromage frais, virtually fat free, natural	BN	1	49	7.7	0.1	4.6	4.4	0	0.1		37	127	0.06	23	3	0	1	15	0
14-336	Fruit cocktail, canned in juice, whole contents	FA	1	45	0.4	0	11.7	11.7		0		3	9	0.4		9	0	0	6	14
14-097	Fruit cocktail, canned in syrup, whole contents	FA	1	57	0.4	0	14.8	14.8		0		3	5	0.3		9	0	0	5	4
12-232	Fruit fool, homemade	BR	1	163	1	9.3	20.2	16.1		5.8		13	38	0.4		150	0.1	0		17
17-107	Fruit gums/jellies	SEC	1	324	6.5	0	79.5	58.7		0		30	5	0.1			0	0	0	0
17-673	Fruit juice drink, carbonated, no added sugar, ready to drink	PCA	1	2	0	0	0.6	0.6	0	0		0	7	0	0	16	0	0	1	1
17-735	Fruit juice drink, carbonated, ready to drink	PCA	1	27	0	0	7.2	7.2	0	0		8	7	0	0	16	0	0	1	1
17-742	Fruit juice drink, no added sugar, ready to drink	PCC	1	4	0.2	0	0.9	0.9	0	0		5	5	0	0	0	0	0	2	5
17-847	Fruit juice drink/squash, diluted	PCC	1	7	0	0	1.8	1.8	0	0		8	1	0	0	23	0	0	0	
17-846	Fruit juice drink/squash, no sugar added, diluted	PCC	1	1	0	0	0.3	0.3	0	0		22	1	0	0		0	0	0	
17-739	Fruit juice drink/squash, no sugar added, undiluted	PCC	1	6	0.1	0	1.4	1.4	0	0		110	5	0	0		0	0	2	
17-741	Fruit juice drink/squash, ready to drink	PCC	1	37	0.1	0	9.8	9.8	0	0		5	6	0	0		0	0	2	
17-738	Fruit juice drink/squash, undiluted	PCC	1	34	0.1	0	8.9	8.9	0	0		40	6	0	0	115	0	0	2	
17-746	Fruit juice, mixed	PE	1	40	0.4	0	10.3	10.3	0.8	0		2	7	0.07	0		0	0	11	33
17-824	Fruit pastilles	SEC	1	327	2.8	0	84.2	59.3		0		33	28	0.4			0	0	0	0
14-333	Fruit salad, homemade	FA	1	59	0.7	0.3	14.3	14				1	12	0.16		4	0	0		24
15-806	Fu-fu, sweet potato, homemade	DR	1	109	1.6	0.3	25.9			0.09		37	23	0.81		601	0	0		15
15-807	Fu-fu, yam, homemade	DR	1	155	2.1	0.3	37.4			0.09		16	13	0.54		0	0	0		4
17-683	Fudge, homemade	SEC	1	435	3.4	13.1	80.8	80.8	0	8.29		156	126	0.23	15	169	0.9	0.3	4	0
11-913	Gajjeralla	AS	1	272	3.6	12.3	39.3	39.3	2.1	4.81		93	139	0.36		494	0	0.1		0
13-829	Garam masala	H	1	379	15.6	15.1	45.2					97	760	32.6		57	0	0	0	0
15-642	Garlic mushrooms, not coated, homemade	DR	1	134	1.2	14.1	0.5	0.4		8.85		128	6	0.24	9	179	0.2	0.1	21	1
13-830	Garlic powder	H	1	246	18.7	1.2	42.7	4.2		0.2		19	65	3.9		0	0	0	0	0
13-244	Garlic, raw	DG	0.79	98	7.9	0.6	16.3	1.6		0.1		4	19	1.9	3	0	0	0	5	17
11-526	Gateau, chocolate based, frozen	AN	1	295	3.5	15.7	37.2	17.4		10.3	0.16	173	49	1.5		115		0.2	2	0
11-530	Gateau, fruit, frozen	AN	1	248	3.2	12.3	33.3	14.9		7.89	0.13	128	40	0.7	35	118	0	0.2	6	4
17-360	Gelatine	WY	1	338	84.4	0	0	0	0	0		330	250	2.1	6	0	0	0	0	0
12-502	Ghee made from vegetable oil	BTM	1	900	0.1	100	0	0	0	46.72	0.17	1	0	0	0	0	0	0	0	0
17-640	Ghee, butter	OF	1	878	0.1	97.6	0	0	0	58.42		1	1	0	44	1233	1.1	0	0	0
13-246	Gherkins, pickled, drained	DG	0.67	14	0.9	0.1	2.6	2.4	1.5	0		690	20	0.7		0	0	0	6	1
13-245	Gherkins, raw	DG	0.95	12	1	0.1	1.8	1.6		0		11	25	0.3		23	0	0	18	11
18-394	Giblets, chicken, boiled	MG	0.69	156	22.9	7.1	0	0				67	10	6.8				15	420	6
18-393	Giblets, chicken, raw	MG	0.69	142	17.1	8.2	0	0				82	10	6.7		5500		14	530	12
18-395	Giblets, turkey, boiled	MG	0.48	192	28.1	8.8	0	0				63	34	5.8		3100		8	330	3
13-890	Ginger, fresh	H	0.93	44	1.8	0.8	8.1	1.7	2	0.2		13	16	0.6		0	0	0	11	5
13-832	Ginger, ground	H	1	284	7.4	3.3	60	19.8	14.1	1.57		34	97	46.8		37	0	0	0	0
11-1079	Gingerbread, homemade	AN	1	371	5.6	11.3	65.9	34.7	1.7	3.74		253	62	1.46				0.4	7	0
17-049	Glucose liquid, BP	SC	1	318	0	0	84.7	40.2		0		150	8	0.5	0	0	0	0	0	0
18-375	Goose, meat, raw, fat and skin	MCE	1	361	16.5	32.8	0	0		9.5		61	7	2.2		17		2	8	0
18-376	Goose, meat, roasted, fat and skin	MCE	1	301	27.5	21.2	0	0	0	6.6		80	10	3.3		21		2	12	0
14-100	Gooseberries, cooking, raw	FA	0.91	19	1.1	0.4	3	3				2	28	0.3	0	18	0	0	8	14
14-101	Gooseberries, cooking, stewed with sugar	FA	1	54	0.7	0.3	12.9	12.9				7	19	0.3	0	7	0	0	6	11
14-102	Gooseberries, cooking, stewed without sugar	FA	1	16	0.9	0.3	2.5	2.5				2	23	0.3	0	7	0	0	6	11
14-103	Gooseberries, dessert, raw	FA	0.93	40	0.7	0.3	9.2	9.2		0.1		1	19	0.6	0	10	0	0	8	26
19-583	Goulash, homemade	MR	1	79	6.9	3	6.5	1.7		0.81		254	12	0.9	5	30	0.2	0	10	8
13-248	Gourd, ash, raw	DG	0.72	12	0.5	0.1	2.3			0		5	23	0.6		1	0	0		11
13-249	Gourd, bottle, raw	DG	0.85	13	0.4	0.1	2.7			0		2	17	0.5		3	0	0	6	5
13-250	Gourd, kantola, raw	DG	0.74	28	1.9	1	3	0.9				8	31	2		265	0	0		295
13-252	Gourd, karela, raw	DG	0.93	11	1.6	0.2	0.8	0				1	19	1.4		57	0	0	45	185
13-254	Gourd, ridge, raw	DG	0.62	17	0.8	0.1	3.3	3.1		0		2	12	0.3		4	0	0	37	3
13-255	Gourd, snake, raw	DG	0.94	21	0.5	0.3	4.1					25	26	0.3		16	0	0	15	0
13-256	Gourd, tinda, raw	DG	0.99	21	1.4	0.2	3.6	2.8				35	25	0.9		2	0	0		18
17-745	Grape juice, unsweetened	PE	1	62	0.3	0.1	16	16	0	0		7	19	0.9		0	0	0	1	0
14-275	Grapefruit juice, unsweetened	PE	1	33	0.4	0.1	8.3	8.3	0	0		7	14	0.2		0	0	0	6	31
14-107	Grapefruit, canned in juice, whole contents	FA	1	30	0.6	0	7.3	7.3		0		10	22	0.3		0	0	0	6	33
14-384	Grapefruit, flesh only, raw	FA	1	34.077	0.888	0.5	6.94	6.94	0.9	0.07		0.78	23.2	0.09	0	51.667	0	0	23	35
14-385	Grapefruit, flesh only, raw, weighed with peel and pips	FA	0.71	24	0.6	0.4	4.9	4.9	0.6	0.05		1	16	0.06	0	37	0	0	16	25
14-350	Grapes, average	FA	1	65	0.7	0.2	16.1	16.1	1.3	0.06		1	10	0.23	1	1	0	0	6	2
14-351	Grapes, average, weighed with pips	FA	0.98	64	0.7	0.2	15.8	15.8	1.3	0.06		1	10	0.23	1	1	0	0	6	2
14-322	Grapes, green	FA	1	62	0.7	0.2	15.2	15.2	1.2	0.07		1	8	0.21	1	0	0	0	6	2
14-323	Grapes, red	FA	1	67	0.6	0.1	17	17	1.3	0.04		1	11	0.24	1	2	0	0	6	3
17-724	Gravy instant granules	WY	1	407	4.4	16.1	65.2	5.3	1.6	10.66		5300	22	0.5			0	0	0	0
17-725	Gravy instant granules, made up with water	WY	1	30	0.3	1.2	4.7	0.4	0.1	0.77		385	2	0.04			0	0	0	0
13-608	Green beans, dried	DI	1	246	21.6	4.4	31.9	22.6	35	0.82		0	535	10.7	17		0	0	0	0
14-111	Greengages, raw	FA	1	41	0.8	0.1	9.7	9.7		0		1	17	0.4		16	0	0	3	5
14-112	Greengages, raw, weighed with stones	FA	0.95	38	0.7	0.1	9.2	9.2		0		1	16	0.4		15	0	0	3	5
14-113	Greengages, stewed with sugar	FA	1	81	0.7	0.1	20.7	20.7		0		0	15	0.4		14	0	0	0	3
14-114	Greengages, stewed with sugar, weighed with stones	FA	0.96	78	0.7	0.1	19.9	19.9		0		0	14	0.3		14	0	0	0	3
14-116	Greengages, stewed without sugar, weighed with stones	FA	0.95	34	0.6	0.1	8.3	8.3		0		1	14	0.4		13	0	0	0	3
14-115	Greengages, stones, removed, stewed without sugar	FA	1	36	0.7	0.1	8.7	8.7		0		1	15	0.4		14	0	0	0	3
14-117	Grenadillas, flesh and seeds	FA	0.51	42	2.8	0.3	7.5	7.5		0.1		28	16	1.1		2	0	0		20
18-377	Grouse, meat only, roasted	MCG	1	128	27.6	2	0	0		0.5		110	45	4.6				1	37	0
18-378	Grouse, meat only, roasted, weighed with bone	MCG	0.46	59	12.7	0.9	0	0		0.2		51	21	2.1				0	17	0
17-797	Guacamole, homemade	WC	1	128	1.4	12.7	2.2	1.3		2.67		5	10	0.33	2	18	0	0	15	13
14-118	Guava, flesh only, raw	FA	1	26	0.8	0.5	5	4.9				5	13	0.4		73	0	0		230
14-119	Guava, raw, weighed with skin and pips	FA	0.9	24	0.7	0.5	4.5	4.4				5	12	0.4		65	0	0		210
11-1081	Gulab jamen/jambu, homemade	AP	1	273	6.5	6.6	49.9	35.6	0.5	0.62		115	207	0.37		69	0.2	0.4	8	1
11-1083	Gulab jamen/jambu, retail	AP	1	306	7.2	12.8	43.3	38.9		4.38		106	249	0.26		76	0.1	0.6	11	1
16-063	Haddock, coated in crumbs, frozen, fried in blended oil	JA	1	196	14.7	10	12.6	0				290	120	0.8	250	0	0	1		0
16-064	Haddock, coated in crumbs, frozen, fried in blended oil, weighed with bones and skin	JA	0.8	157	11.8	8	10.1	0				230	96	0.6	200	0	0	1		0
16-062	Haddock, coated in crumbs, frozen, raw	JA	0.81	141	13.8	5.2	10.5	0				290	120	0.6	210	0	0	1		0
16-057	Haddock, fillets, flesh only, in flour, fried in blended oil, weighed with bones and skin	JA	0.87	120	18.4	3.6	3.9	0		0.4		62	43	0.2	290	0	0	2		0
16-058	Haddock, fillets, flesh only, in flour, fried in dripping	JA	1	138	21.1	4.1	4.5	0		2.3		71	49	0.2	330			2		0
16-059	Haddock, fillets, flesh only, in flour, fried in dripping, weighed with bones and skin	JA	0.87	120	18.4	3.6	3.9	0		2		62	43	0.2	290			2		0
16-060	Haddock, fillets, flesh only, in flour, fried in sunflower oil	JA	1	138	21.1	4.1	4.5	0		0.5		71	49	0.2	330	0	0	2		0
16-061	Haddock, fillets, flesh only, in flour, fried in sunflower oil, weighed with bones and skin	JA	0.87	120	18.4	3.6	3.9	0		0.4		62	43	0.2	290	0	0	2		0
16-376	Haddock, flesh only, grilled	JA	0.88	98	23.9	0.3	0	0	0	0.06	0.1	92	20	0.17	421	1	0	2.4	6	0
16-471	Haddock, flesh only, grilled, fillets weighed with bones and skin	JA	0.88	87	21	0.3	0	0	0	0.05	0.09	81	18	0.15	370	1	0	2.1	5	0
16-473	Haddock, flesh only, poached	JA	0.88	96	22.8	0.5	0	0	0	0.11	0.11	87	14	0.15	409	1	0	2.4	13	0
16-474	Haddock, flesh only, poached, fillets weighed with bones and skin	JA	0.87	84	19.8	0.5	0	0	0	0.1	0.09	76	12	0.13	355	1	0	2.1	11	0
16-375	Haddock, flesh only, raw	JA	0.88	75	17.8	0.4	0	0	0	0.09	0.09	68	11	0.12	320	1	0	1.9	10	0
16-402	Haddock, flesh only, smoked, poached	JA	1	92	21.8	0.5	0	0	0	0.09	0.19	464	24	0.17	217	2		2.4	8	0
16-475	Haddock, flesh only, smoked, poached, fillets weighed with bones and skin	JA	0.88	80	19.2	0.4	0	0	0	0.08	0.17	408	21	0.15	191	2		2.1	7	0
16-492	Haddock, flesh only, smoked, raw	JA	0.89	83	19.7	0.5	0	0	0	0.08	0.17	420	22	0.15	196	0	0	2.1	7	0
16-493	Haddock, flesh only, smoked, steamed	JA	1	95	22.5	0.5	0	0	0	0.09		549	29	0.2	257	2	0	2.4	8	0
16-494	Haddock, flesh only, smoked, steamed, weighed with bones and skin	JA	0.89	84	20	0.5	0	0	0	0.08		489	25	0.18	229	2		2.2	7	0
16-377	Haddock, flesh only, steamed	JA	0.87	93	21.8	0.6	0	0	0	0.12	0.19	84	14	0.16	381	1	0	2.1	9	0
16-472	Haddock, flesh only, steamed, fillets weighed with bones and skin	JA	0.87	81	19	0.5	0	0	0	0.1	0.17	73	13	0.14	331	1	0	1.9	8	0
16-052	Haddock, in batter, fried in blended oil	JA	1	232	17.1	14	10	0		1.5		180	180	0.4			0		27	0
16-053	Haddock, in batter, fried in dripping	JA	1	232	17.1	14	10	0		7.8		180	180	0.4			0		27	0
16-495	Haddock, in batter, fried in retail blend oil	JA	1	232	17.1	14	10	0		7.22		180	180	0.4		0	0		27	0
16-055	Haddock, in batter, fried in sunflower oil	JA	1	232	17.1	14	10	0		2		180	180	0.4			0		27	0
19-132	Haggis, boiled	MI	1	310	10.7	21.7	19.2	0		7.6		770	29	4.8		1800	0.1	2	8	0
16-071	Hake, flesh only, grilled	JA	1	113	22.2	2.7	0	0		0.4		130	17	0.6			0			0
16-072	Hake, flesh only, grilled, weighed with bones and skin	JA	0.65	74	14.4	1.8	0	0		0.3		84	11	0.4			0			0
16-070	Hake, flesh only, raw	JA		92	18	2.2	0	0		0.3		100	14	0.5			0			0
16-074	Halibut, flesh only, grilled	JA	1	121	25.3	2.2	0	0		0.4		71	34	0.6	47			1	11	0
16-076	Halibut, flesh only, poached	JA	1	154	24.7	5.7	1.1	1.1		2.7		100	58	0.6	47	45		1	11	0
16-077	Halibut, flesh only, poached, weighed with bones and skin	JA	1	142	22.7	5.3	1	1		2.5		96	54	0.5	44	41		1	10	0
16-073	Halibut, flesh only, raw	JA		103	21.5	1.9	0	0		0.3		60	29	0.5	40			1	9	0
16-075	Halibut, grilled, weighed with bones and skin	JA	0.78	95	19.7	1.7	0	0		0.3		55	27	0.5	37			1	8	0
17-798	Halva, carrot, homemade	SEC	1	354	4.8	16.6	44	43.3	4.7	7.38		94	162	0.69	35	2258	0	0.9	14	2
17-799	Halva, semolina, homemade	SEC	1	342	2.2	16.7	49.1	37.6		7		13	12	0.45		0	0	0	3	0
19-496	Ham	MAA	1	107	18.4	3.3	1	1	0.1	1.1	0.06	800	7	0.7	5	0		1	19	0
19-021	Ham, gammon joint, boiled	MAA	1	204	23.3	12.3	0	0	0	4.11	0.26	1180	9	0.8	9	0	0.8	0	3	0
19-020	Ham, gammon joint, raw	MAA	0.92	138	17.5	7.5	0	0	0	2.5	0.26	880	7	0.6	7	0	0.6	0	4	0
19-505	Ham, gammon rashers, grilled	MAA	1	199	27.5	9.9	0	0	0	3.4	0.19	1360	8	0.8	8	0	0.8	1	3	0
18-379	Hare, meat only, stewed	MEA	1	192	29.9	8	0	0				40	21	10.8						0
18-380	Hare, meat only, stewed, weighed with bone	MEA	0.73	139	21.8	5.8	0	0				29	15	7.9						0
14-874	Hazelnuts, kernel only	GA	1	650	14.1	63.5	6	4	6.9	4.55	0.12	6	140	3.2	17	0	0	0	72	0
14-885	Hazelnuts, kernel only, weighed with shells	GA	0.38	247	5.4	24.1	2.3	1.5	2.6	1.73		2	53	1.2	6	0	0	0	27	0
18-396	Heart, lamb, raw	MG	0.73	129	17.1	6.8	0	0		2.1	0.13	140	7	3.6		0		8	2	7
18-492	Heart, lamb, roasted	MG	1	226	25.3	13.9	0	0	0			84	7	6		0	0.1	6	2	2
18-398	Heart, ox, raw	MG	0.79	104	18.2	3.5	0	0		1.7		88	5	5		0		13	4	7
18-399	Heart, ox, stewed	MG	1	157	27.8	5.1	0	0		2.5		65	9	6.2		0		13	5	2
18-400	Heart, pig, raw	MG	0.83	97	17.1	3.2	0	0		1.2	0.02	80	6	4.8		0		8	2	5
18-401	Heart, pig, stewed	MG	1	162	25.1	6.8	0	0				76	10	5.3		0		2	3	2
16-176	Herring, flesh only, grilled	JC	1	181	20.1	11.2	0	0	0	2.8		160	79	1.6	38	34	16.1	15	10	0
16-177	Herring, flesh only, grilled, weighed with bones and skin	JC	0.68	123	13.7	7.6	0	0		1.9		110	54	1.1	26	23	10.9	10	7	0
16-175	Herring, flesh only, raw	JC	0.5	190	17.8	13.2	0	0		3.65	1.83	120	60	1.2	29	44	19	13	9	0
16-183	Herring, pickled	JC	0.57	209	16.7	11.1	10	10				830	13	0.7		37	16		1	0
17-848	High juice drink, diluted	PCC	1	32	0.1	0	8.5	8.5	0	0		2	3	0	0		0	0	1	
17-674	High juice drink, no added sugar, undiluted	PCC	1	18	0.3	0	4.6	4.6	0	0		100	14	0	0		0	0	4	
17-740	High juice drink, undiluted	PCC	1	161	0.3	0	42.6	42.6	0	0		11	14	0	0		0	0	4	
16-184	Hilsa, raw	JC		262	21.8	19.4	0	0				52	180	2.1				4		
16-079	Hoki, grilled	JA	1	121	24.1	2.7	0	0		0.5		120	21	1		0	0			0
16-078	Hoki, raw	JA		85	16.9	1.9	0	0		0.3		86	15	0.7		0	0			0
17-800	Hollandaise sauce, homemade	WC	1	717	5.1	77.9	0.9	0.5	0.1	46.36		630	63	2.06	33	1019	4.2	2.5	23	1
17-050	Honey	SC	1	288	0.4	0	76.4	76.4	0	0		11	5	0.4	0	0	0	0		0
17-051	Honey and comb	SC	1	281	0.6	4.6	74.4	74.4		0		7	8	0.2	0	0	0	0		0
17-801	Horlicks powder, made up with semi-skimmed milk	PAA	1	83	4.1	1.8	13.5	8.5	0.4	1.1		93	319	1.18		126	2.1	0.9	24	9
17-802	Horlicks powder, made up with skimmed milk	PAA	1	72	4.1	0.6	13.5	8.5	0.4	0.26		95	323	1.19		110	2.1	0.8	24	9
17-803	Horlicks powder, made up with whole milk	PAA	1	98	4.1	3.5	13.3	8.4	0.4	2.18		93	319	1.18		142	2.1	0.9	23	9
17-731	Horlicks, powder	PAA	1	379	9.4	3.1	83.7	38.9	3.4	1.3		500	1910	10.5		978	18.5	1.2	160	73
17-314	Horseradish sauce	WCN	1	153	2.5	8.4	17.9	15	2.5	1.1	0.66	910	43	0.6		0	0	0		0
13-258	Horseradish, raw	DG	0.45	62	4.5	0.3	11	7.3				8	120	2		0	0	0		120
11-1084	Hot cross buns, homemade	AP	1	312	7.3	5.8	58.3	23.4		1.95		77	111	1.41		63	0.6	0.3	28	0
19-522	Hot pot, lamb/beef with potatoes, retail, reheated	MR	1	108	7.2	4.4	10.6	1	1.9	1.7	0.12	200	17	0.8				1	25	0
13-556	Houmous	DB	1	307	6.8	26.7	10.5	0.6	4.9			410	41	1.9			0	0	42	1
12-510	Ice cream bars/choc ices, chocolate coated, luxury	BP	1	336	3.9	21.1	34.9	32.9		14.21	0.06	64	121	1.2	23	502	0	0.3	7	0
12-384	Ice cream bars/choc ices, non-dairy, with chocolate flavoured coating	BP	1	295	3.2	21.7	23.2	20.5	0	18.4		70	84	0.27		0	0			
12-385	Ice cream desserts, frozen	BP	1	251	3.5	17.6	21	19.7	0	14.17		62	93	0.19	20	3	0.3	0.4	3	0
17-689	Ice cream sauce, topping, strawberry and chocolate flavours	SC	1	276	0.4	0.2	72.7	62.3		0		0	9	0.79		0	0	0	0	0
12-581	Ice cream with cone, non-dairy, vanilla	BP	1	200	2.9	7.5	32	22.6	0.3	4.82		81	80	0.43	21	2	0	0.7	8	1
12-582	Ice cream with wafers, non-dairy, vanilla	BP	1	199	2.9	7.5	31.7	22.7	0.3	4.84		80	80	0.42	21	2	0	0.7	8	1
12-511	Ice cream, dairy, luxury, with chocolate/caramel	BP	1	262	4.2	13.9	32.2	28.4	1.3	8.97	0.1	75	108	1.41	17	148	0	0.2	4	1
12-508	Ice cream, dairy, vanilla, soft scoop	BP	1	169	3.2	8.2	22	22	0.2	5.19	0.08	63	104	0.06	30	99	0.5	0.5	6	1
12-509	Ice cream, non dairy, vanilla, soft scoop	BP	1	192	2.6	7.7	29.8	23.5	0.2	5.01	0.01	76	80	0.35	22	2	0	0.7	8	1
12-482	Ice cream, virtually fat free alternative	BP	1	102	4.4	0.8	20.6	19	0						25		0	0.5	7	
11-828	Iced buns, retail	AN	1	322	6	7.8	60.8	25.8	2.5	3.62	0.26	228	294	1.62	0		0	0	22	0
17-783	Icing, butter, homemade	S	1	507	0.2	29.4	63.4	62.8	0	18.61		269	8	0.32	14	378	0.3	0.1	0	0
17-804	Icing, fondant, homemade	S	1	343	1.3	0	90.1	88.9	0	0		30	9	0.18	0	0	0	0	1	1
17-583	Icing, glace, homemade	SC	1	333	0	0	88.9	88		0		10	2	0.42	0	0	0	0	0	0
17-805	Icing, Royal, homemade	SC	1	354	1.1	0	93.4	92.4	0	0		30	2	0.45	0	0	0	0	1	0
12-583	Instant dessert powder, made up with skimmed milk	BR	1	96	3.3	3.2	14.4	11		2.89		229	106	0.11	25			0.7	7	1
12-584	Instant dessert powder, made up with whole milk	BR	1	121	3.2	6	14.3	10.9		4.69		228	102	0.1	26			0.8	6	2
17-732	Instant drinks powder, chocolate, low calorie	PAA	1	359	16	11.1	52	33.6		8.05		1170	411	7.5	178	3	0.8	0.2	13	0
17-825	Instant drinks powder, malted, unfortified	PAA	1	388	5.7	6.2	82.5	54.8	2.1	3.8		400	349	0.6		1	0	0	18	0
16-185	Jackfish, raw	JC	0.56	108	21.7	2.4	0	0				53	34	1.6	30	65	13	5		0
13-259	Jackfruit, raw	DG	0.29	88	1.3	0.3	21.4	20.6				3	26	0.7		35	0	0		10
11-739	Jaffa cakes	AM	1	354	4.4	8.5	69.3	51.6	1.5	4.33	0.08	85	46	2.61	5	17	0	0.4	9	2
11-846	Jam tarts, retail	AS	1	353	3.2	13.5	58.2	32.1	1.4	5.54	0.25	26	22	0.27	0	14	0	0	5	0
17-073	Jam, fruit with edible seeds	SC	1	261	0.6	0	69	69		0		29	12	0.2	7	0	0	0	0	10
17-075	Jam, reduced sugar	SC	1	123	0.5	0.1	31.9	31.9	1.7	0		20	19	0.36	2	4	0	0	0	26
17-688	Jam, stone fruit	SC	1	261	0.4	0	69.3	69.3	1	0		46	10	0.2	7	0	0	0	0	
14-121	Jambu fruit, flesh only	FA	0.83	55	0.7	0.3	12.4			0.1		26	11	1.1			0	0		12
11-1088	Jellabi, homemade	AP	1	369	4.2	14.9	57.5		1.6	1.12		2	43	0.99		0	0	0		0
12-240	Jelly, made with skimmed milk	BR	1	73	2.6	0	16.8	16.8		0		29	59	0.4		0	0	0.2	2	1
12-237	Jelly, made with water	BR	1	61	1.2	0	15.1	15.1	0	0		5	7	0.4		0	0	0	0	0
12-516	Jelly, sugar free, made with water	BR	1	6	1.6	0	0	0	0	0		5	7	0.4		0	0	0	0	0
16-080	John Dory, raw	JA		89	19	1.4	0	0		0.3		60	40			0	0			0
14-122	Jujube, flesh only	FA	0.92	87	1.5	0.3	19.7	19.7		0.1		4	30	0.6		4	0	0		57
16-081	Kalabasu, raw	JA		68	14.7	1	0	0					320	0.8		0	0			0
16-186	Katla, raw	JA		100	19.5	2.4	0	0				50	530	0.9		0	0	1		0
19-615	Kebabs, pork and pineapple, homemade	MR	1	170	14.4	9.9	5.9	6.1		2.44		78	15	1.01	5	24	0.4	0.5	10	18
16-447	Kedgeree, homemade	JR	1	167	15.9	7.7	9.1	0	0.2	2.37		343	33	0.62	127			1.8	14	0
15-809	Khadhi	DR	1	63	3.4	2.8	6.6	4.5		1.6		37	97	0.66		31	0	0.1		1
15-810	Khatiyu	DR	1	192	8.5	7	25.8	3.8	0.1	0.54		25	61	1.83		8	0	0	16	0
19-587	Kheema, beef, homemade	MR	1	160	11.7	10.8	4.6	2.6		3.69		44	28	2.17	6	41	0.4	0.8	10	4
19-480	Kheema, lamb, homemade	MR	1	178	11	13.4	4	2.4	1.5	3.84		37	30	1.84	4	41	0.4	0.8	7	4
19-593	Kheema, lamb, reduced fat, homemade	MR	1	142	11.4	9.4	3.2	1.6	1.6	3.32		39	35	1.92	5	47	0.4	0.8	7	4
15-528	Khichadi, with butter ghee	DR	1	169	4.8	5.2	27.3	0.2		3.03		495	24	0.99		32	0.1	0	11	0
15-529	Khichadi, with vegetable oil	DR	1	169	4.8	5.2	27	0.2		0.76		495	24	0.98		1	0	0	11	0
18-493	Kidney, lamb, fried in corn oil	MG	1	188	23.7	10.3	0	0	0			230	14	11.2		110	0.6	54	70	5
18-402	Kidney, lamb, raw	MG	0.86	91	17	2.6	0	0		0.9		150	8	5.5		96		17	8	9
18-404	Kidney, ox, raw	MG	0.88	88	17.2	2.1	0	0		0.8		170	11	7.2	15	170		15	63	8
18-405	Kidney, ox, stewed	MG	1	138	24.5	4.4	0	0	0	1.4		150	17	9				38	130	5
18-407	Kidney, pig, fried	MG	1	202	29.2	9.5	0	0				220	12	9.1				28	30	12
18-406	Kidney, pig, raw	MG	0.9	86	15.5	2.7	0	0		0.9	0.01	200	10	6.4	7	115		40	39	7
18-408	Kidney, pig, stewed	MG	1	153	24.4	6.1	0	0		2		370	13	6.4		46		15	43	11
16-398	Kippers, flesh only, boil in the bag, with butter, cooked	JC	0.88	193	18.6	13.2	0	0	0	2.96	2.19	860	47	1.11	13	33	11.1	9.5	3	0
16-397	Kippers, flesh only, grilled	JC	0.77	245	21.7	17.6	0	0	0	3.74	3.35	947	39	1.51	24	26	10.1	11.1	3	0
16-476	Kippers, flesh only, grilled, fillets weighed with bones and skin	JC	0.89	219	19.3	15.7	0	0	0	3.33	2.98	843	34	1.34	21	23	9	9.9	2	0
14-371	Kiwi fruit, flesh only, raw	FA	1	44	0.8	0.9	8.6	8.3	2.7	0.07	0.4	1	33	0.22	2	6.667	0	0	33	71
14-373	Kiwi fruit, flesh only, raw, weighed with skin	FA	0.73	32	0.6	0.7	6.2	6	2	0.05	0.29	1	24	0.16	1	5	0	0	24	52
12-605	Knickerbocker glory, homemade	BP	1	128	2.4	6.3	16.4	14.1		2.83		30	48	0.52		24	0	0.2	13	17
19-642	Kofta, beef, homemade	MR	1	290	25.3	20.5	1.3	0.8	0.3	8.52		116	34	2.69	17	22	1.2	2.2	12	2
19-594	Kofta, lamb, coated with breadcrumbs, homemade	MR	1	277	23.8	16	9.7	0.9		7.08		139	52	2.94		26	1.2	2	7	2
13-576	Kohl rabi, boiled in unsalted water	DG	1	18	1.2	0.2	3.1	3		0		3	21	0.2	1	0	0	0	47	27
13-261	Kohl rabi, raw	DG	0.7	23	1.6	0.2	3.7	3.6		0		4	30	0.3	1	0	0	0	82	43
12-606	Kulfi, homemade	BP	1	457	5.7	42.4	13.8	13.6		24.22		55	158	0.33	51	595	0.2	1.1	13	1
14-125	Kumquats, whole fruit, raw	FA	1	43	0.9	0.5	9.3	9.3				6	25	0.6		30	0	0		39
17-212	Lager, alcohol-free	QA	1	7	0.4	0	1.5	1.2	0	0		2	3	0		0	0	0	5	0
17-676	Lager, extra strong	QA	1	60	0.3	0	2.4	2.4	0	0		7	5	0		0	0	0	12	0
17-750	Lager, low alcohol	QA	1	16	0.3	0	0.5	0.5	0	0		10	7	0		0	0	0	9	0
17-751	Lager, premium	QA	1	29	0.3	0	0	0	0	0		7	5	0		0	0	0	12	0
17-749	Lager, standard	QA	1	24	0.3	0	0	0	0	0		7	5	0		0	0	0	12	0
19-598	Lamb stir-fried with vegetables, homemade	MR	1	244	16.4	18.4	2.3	2		7.36		237	20	1.84		46	0.3	1.3	10	7
19-600	Lamb's heart casserole, homemade	MR	1	161	11.8	8.1	9.9	0.6		2.91		412	28	2.46		31		3.6	4	2
18-478	Lamb, average, raw, lean and fat	MAE	1	187	19	12.3	0	0	0	5.36	0.27	58	7	1.4	2	9	0.7	1	11	0
18-103	Lamb, best end neck cutlets, barbecued, lean	MAE	1	236	27.7	13.9	0	0		6.5	0.25	82	24	2	6	0	0.6	3	11	0
18-105	Lamb, best end neck cutlets, barbecued, lean and fat	MAE	1	342	24.3	27.2	0	0		13.2		80	20	1.8	6	8	0.6	2	9	0
18-106	Lamb, best end neck cutlets, barbecued, lean and fat, weighed with bone	MAE	0.72	246	17.5	19.6	0	0		9.5		57	14	1.3	4	6	0.4	1	6	0
18-104	Lamb, best end neck cutlets, barbecued, lean, weighed with fat and bone	MAE	0.51	120	14.1	7.1	0	0		3.3		42	12	1	3	0	0.3	1	6	0
18-107	Lamb, best end neck cutlets, grilled, lean	MAE	1	238	28.5	13.8	0	0		6.5		84	23	1.9	6	0	0.6	3	4	0
18-109	Lamb, best end neck cutlets, grilled, lean and fat	MAE	1	367	24.5	29.9	0	0		14.5		81	19	1.7	6	9	0.6	2	4	0
18-110	Lamb, best end neck cutlets, grilled, lean and fat, weighed with bone	MAE	0.72	259	17.6	21	0	0		10.4		58	14	1.2	4	7	0.4	1	3	0
18-108	Lamb, best end neck cutlets, grilled, lean, weighed with fat and bone	MAE	0.48	114	13.7	6.6	0	0		3.1		40	11	0.9	3	0	0.3	1	2	0
18-101	Lamb, best end neck cutlets, raw, lean and fat	MAE	1	316	16.3	27.9	0	0		13.6		58	11	1	8	15	0.4	1	11	0
18-102	Lamb, best end neck cutlets, raw, lean and fat, weighed with bone	MAE	0.74	231	11.9	20.4	0	0		9.9		42	8	0.7	6	11	0.3	1	8	0
18-111	Lamb, breast, raw, lean	MAE	1	179	19.6	11.2	0	0		5.2		86	8	1.2	8	9	0.4	2	7	0
18-112	Lamb, breast, raw, lean and fat	MAE	1	287	16.2	24.7	0	0		11.9		69	8	1	8	16	0.4	2	6	0
18-113	Lamb, breast, roasted, lean	MAE	1	273	26.7	18.5	0	0	0	8.6		93	8	1.6	6	0	0.6	3	6	0
18-114	Lamb, breast, roasted, lean and fat	MAE	1	359	22.4	29.9	0	0	0	14.3		85	9	1.4	6	10	0.5	2	5	0
18-117	Lamb, chump chops, fried, lean	MAE	1	213	28.1	11.2	0	0		5	0.23	74	33	2.4	6	0	0.6	3	2	0
18-119	Lamb, chump chops, fried, lean and fat	MAE	1	308	24.7	23.2	0	0		10.8		72	27	2.1	6	7	0.6	2	2	0
18-120	Lamb, chump chops, fried, lean and fat, weighed with bone	MAE	0.83	256	20.5	19.3	0	0		9		60	22	1.7	5	6	0.5	2	2	0
18-118	Lamb, chump chops, fried, lean, weighed with fat and bone	MAE	0.63	135	17.7	7.1	0	0		3.2		47	21	1.5	4	0	0.4	2	1	0
18-115	Lamb, chump chops, raw, lean and fat	MAE	1	242	18.3	18.8	0	0		8.8		56	15	1.5	10	11	0.5	3	2	0
18-116	Lamb, chump chops, raw, lean and fat, weighed with bone	MAE	0.87	211	15.9	16.4	0	0		7.6		49	13	1.3	9	10	0.4	3	2	0
18-122	Lamb, chump steaks, fried, lean and fat	MAE	1	283	24.8	20.4	0	0		9.4		71	28	2.1	6	6	0.6	2	2	0
18-121	Lamb, chump steaks, raw, lean and fat	MAE	1	222	18.6	16.4	0	0		7.6		56	15	1.5	10	10	0.6	3	2	0
18-100	Lamb, fat, average, cooked	MAE	1	568	15.4	56.3	0	0	0	28.4		72	11	1.1	6	29	0.5	1	4	0
18-098	Lamb, fat, average, raw	MAE	1	518	13.3	51.6	0	0	0	26.3		36	9	0.7	6	29	0.5	1	4	0
18-099	Lamb, fat, raw, average, extra trimmed	MAE	1	721	6.5	77.2	0	0												
18-475	Lamb, lean only, raw, average	MAE	1	153	20.2	8	0	0	0	3.46	0.16	70	12	1.4	6	6	0.4	2	6	0
18-097	Lamb, lean only, raw, average, extra trimmed	MAE	1	148	20	7.5	0	0												
18-124	Lamb, leg chops, grilled, lean and fat	MAE	1	221	28.3	12	0	0		5		71	28	2.1	6	0	0.3	3	2	0
18-125	Lamb, leg chops, grilled, lean and fat, weighed with bone	MAE	0.84	186	23.8	10.1	0	0		4.2		59	23	1.8	5	0	0.2	2	2	0
18-131	Lamb, leg joint, roasted, lean	MAE	1	210	30.8	9.6	0	0		3.4		82	10	2.3	6	0	0.6	3	6	0
18-132	Lamb, leg joint, roasted, lean and fat	MAE	1	236	29.7	13	0	0		4.7		82	10	2.2	6	0	0.6	3	6	0
18-133	Lamb, leg steaks, grilled, lean	MAE	1	198	29.2	9	0	0		3.6		70	20	2.2	6	0	0.3	3	2	0
18-134	Lamb, leg steaks, grilled, lean and fat	MAE	1	231	28	13.2	0	0		5.5		71	19	2.1	6	0	0.3	3	2	0
18-126	Lamb, leg, half fillet, braised, lean	MAE	1	204	27.3	10.5	0	0		4.6		58	9	2	6	0	0.6	3	8	0
18-127	Lamb, leg, half fillet, braised, lean and fat	MAE	1	256	25.6	17.1	0	0		7.7		62	10	1.9	6	5	0.6	2	7	0
18-128	Lamb, leg, half knuckle, pot-roasted, lean	MAE	1	201	29.4	9.3	0	0		3.9		58	11	2.1	6	0	0.6	3	3	0
18-129	Lamb, leg, half knuckle, pot-roasted, lean and fat	MAE	1	237	28.1	13.8	0	0	0	6		60	11	2	6	0	0.6	3	3	0
18-130	Lamb, leg, half knuckle, pot-roasted, lean and fat, weighed with bone	MAE	0.73	173	20.5	10.1	0	0		4.4		44	8	1.5	4	0	0.4	2	2	0
18-137	Lamb, leg, whole, roasted well done, lean	MAE	1	208	31.3	9.2	0	0		3.7		62	8	2.3	6	0	0.6	3	3	0
18-138	Lamb, leg, whole, roasted well done, lean and fat	MAE	1	242	29.8	13.6	0	0		5.7		64	9	2.2	6	0	0.6	3	3	0
18-480	Lamb, leg, whole, roasted, lean and fat	MAE	1	240	28.1	14.2	0	0	0	5.93	0.29	64	7	1.72	3	0	0.6	2	2	0
18-479	Lamb, leg, whole, roasted, lean only	MAE	1	203	29.7	9.4	0	0	0	3.8		63	7	1.8	3	0	0.7	2	2	0
18-141	Lamb, loin chops, grilled, lean	MAE	1	213	29.2	10.7	0	0	0	4.9	0.21	80	22	2.1	6	0	0.6	3	6	0
18-477	Lamb, loin chops, grilled, lean and fat	MAE	1	305	26.5	22.1	0	0	0	10.5		81	20	1.9	6	7	0.3	3	6	0
18-496	Lamb, loin chops, grilled, lean and fat, weighed with bone	MAE	0.81	247	21.5	17.9	0	0		8.5		66	16	1.5	5	6	0.2	2	5	0
18-142	Lamb, loin chops, grilled, lean, weighed with fat and bone	MAE	0.61	130	17.8	6.5	0	0		3		49	13	1.3	4	0	0.4	2	4	0
18-145	Lamb, loin chops, microwaved, lean	MAE	1	242	32.4	12.5	0	0		5.7		75	20	2.1	6	0	0.6	3	3	0
18-147	Lamb, loin chops, microwaved, lean and fat	MAE	1	352	27.5	26.9	0	0	0	12.8		74	17	1.8	6	8	0.6	3	3	0
18-148	Lamb, loin chops, microwaved, lean and fat, weighed with bone	MAE	0.82	289	22.5	22.1	0	0		10.5		60	14	1.5	5	7	0.5	2	2	0
18-146	Lamb, loin chops, microwaved, lean, weighed with fat and bone	MAE	0.58	141	18.8	7.3	0	0		3.3		44	12	1.2	3	0	0.3	2	2	0
18-476	Lamb, loin chops, raw, lean and fat	MAE	1	277	17.6	23	0	0	0	10.8		63	13	1.3	7	12	0.8	1	3	0
18-497	Lamb, loin chops, raw, lean and fat, weighed with bone	MAE	0.78	216	13.7	17.9	0	0		8.4		49	10	1	5	9	0.2	1	2	0
18-149	Lamb, loin chops, roasted, lean	MAE	1	257	34.4	13.3	0	0	0	6.1		91	23	2.5	6	0	0.6	3	6	0
18-151	Lamb, loin chops, roasted, lean and fat	MAE	1	359	29.1	26.9	0	0	0	12.8		85	20	2.1	6	8	0.6	3	5	0
18-152	Lamb, loin chops, roasted, lean and fat, weighed with bone	MAE	0.88	316	22.4	20.7	0	0		11.3		75	18	1.8	5	7	0.5	2	4	0
18-150	Lamb, loin chops, roasted, lean, weighed with fat and bone	MAE	0.56	144	19.3	7.4	0	0		3.4		51	13	1.4	3	0	0.3	2	3	0
18-153	Lamb, loin joint, raw, lean and fat	MAE	1	307	16.9	26.6	0	0		12.6		61	13	1.3	7	13	0.4	1	3	0
18-154	Lamb, loin joint, raw, lean and fat, weighed with bone	MAE	0.77	236	13	20.5	0	0		9.7		47	10	1	5	10	0.3	1	2	0
18-155	Lamb, loin joint, roasted, lean	MAE	1	209	28.2	10.7	0	0		4.9		76	15	2	6	0	0.6	3	5	0
18-156	Lamb, loin joint, roasted, lean and fat	MAE	1	303	25.3	22.4	0	0		10.6		75	14	1.8	6	6	0.6	2	5	0
18-157	Lamb, loin joint, roasted, lean and fat, weighed with bone	MAE	0.74	224	18.7	16.6	0	0		7.8		76	10	1.3	4	0	0.4	2	4	0
18-481	Lamb, mince, raw	MAE	1	196	19.1	13.3	0	0	0	6.2		69	17	1.6	6	5	0.8	2	2	0
18-159	Lamb, mince, stewed	MAE	1	208	24.4	12.3	0	0	0	5.94	0.21	59	15	2.1	5	5	0.5	2	9	0
19-608	Lamb, mince, stewed with onions	MR	1	129	10.6	8.5	2.8	0.6	0.4	3.34		317	15	0.96	5	3	0.4	0.8	2	0
18-160	Lamb, neck fillet, raw, lean	MAE	1	203	19.4	13.9	0	0		6.4		61	4	1.2	6	5	0.4	2	1	0
18-161	Lamb, neck fillet, raw, lean and fat	MAE	1	232	18.4	17.6	0	0		8.3		59	5	1.2	6	8	0.4	2	1	0
18-162	Lamb, neck fillet, slices, grilled, lean	MAE	1	284	27.9	19.1	0	0		8.7		78	10	1.9	6	0	0.6	3	7	0
18-163	Lamb, neck fillet, slices, grilled, lean and fat	MAE	1	302	26.3	21.9	0	0		10.3		76	10	1.8	6	0	0.6	2	7	0
18-164	Lamb, neck fillet, strips, stir-fried in corn oil, lean	MAE	1	278	24.4	20	0	0	0	8.17	0.32	68	7	1.8	6	0	0.6	2	7	0
18-165	Lamb, neck fillet, strips, stir-fried in corn oil, lean and fat	MAE	1	301	23.2	23.1	0	0		9.9		70	8	1.7	6	0	0.6	2	6	0
18-188	Lamb, New Zealand, leg, whole, chilled, roasted, lean	MAE	1	207	28.8	10.2	0	0		4.4		82	15	2.1	6	0	0.6	3	10	0
18-189	Lamb, New Zealand, leg, whole, chilled, roasted, lean and fat	MAE	1	230	28	13.1	0	0		5.8		82	15	2	6	0	0.6	3	10	0
18-190	Lamb, New Zealand, leg, whole, frozen, raw, lean and fat, weighed with bone	MAE	0.77	160	15	11.1	0	0		3.7		44	3	1.2	3	0	0.4	2	6	0
18-191	Lamb, New Zealand, leg, whole, frozen, roasted, lean	MAE	1	206	30.6	9.3	0	0		4		62	6	2.5	6	0	0.6	3	5	0
18-192	Lamb, New Zealand, leg, whole, frozen, roasted, lean and fat	MAE	1	243	29	14.1	0	0		6.5		63	7	2.4	6	0	0.6	3	5	0
18-193	Lamb, New Zealand, leg, whole, frozen, roasted, lean and fat, weighed with bone	MAE	0.75	178	21.2	10.3	0	0		4.9		47	5	1.8	4	0	0.4	2	4	0
18-194	Lamb, New Zealand, loin chops, frozen, grilled, lean	MAE	1	249	31.4	13.7	0	0		6.2		80	19	2.3	6	0	0.6	3	6	0
18-196	Lamb, New Zealand, loin chops, frozen, grilled, lean and fat	MAE	1	364	26.9	28.5	0	0		13.5		76	17	2	6	7	0.6	3	5	0
18-197	Lamb, New Zealand, loin chops, frozen, grilled, lean and fat, weighed with bone	MAE	0.79	287	21.2	22.5	0	0		10.7		60	13	1.6	5	6	0.5	2	4	0
18-195	Lamb, New Zealand, loin chops, frozen, grilled, lean, weighed with fat and bone	MAE	0.59	147	18.5	8.1	0	0		3.7		60	11	1.4	4	0	0.3	2	4	0
18-198	Lamb, New Zealand, mince, frozen, stewed	MAE	1	243	20.9	17.7	0	0		8.8		75	12	3.2	6	5	0.6	2	6	0
18-199	Lamb, New Zealand, shoulder, whole, frozen, roasted, lean	MAE	1	251	27.6	15.6	0	0		7.1		81	5	1.9	4	0	0.7	3	5	0
18-200	Lamb, New Zealand, shoulder, whole, frozen, roasted, lean and fat	MAE	1	350	24.6	27.9	0	0		13.3		79	6	1.7	4	7	0.6	3	5	0
18-168	Lamb, rack of, lean, roasted	MAE	1	225	27.1	13	0	0		6.2		77	13	1.8	6	0	0.6	3	6	0
18-166	Lamb, rack of, raw, lean and fat	MAE	1	283	17.3	23.8	0	0		11.5		61	12	1	8	13	0.3	2	12	0
18-167	Lamb, rack of, raw, lean and fat, weighed with bone	MAE	0.72	204	12.5	17.1	0	0		8.3		44	9	0.7	6	9	0.2	1	9	0
18-169	Lamb, rack of, roasted, lean and fat	MAE	1	363	23	30.1	0	0		14.8	0.45	75	12	1.6	6	10	0.6	2	5	0
18-177	Lamb, shoulder joint, roasted, lean	MAE	1	235	28.4	13.5	0	0		6.2		75	9	2.1	6	0	0.6	3	5	0
18-178	Lamb, shoulder joint, roasted, lean and fat	MAE	1	282	25.9	19.8	0	0		9.3		74	9	1.9	6	5	0.6	2	5	0
18-172	Lamb, shoulder, diced, kebabs, grilled, lean and fat	MAE	1	288	28.5	19.3	0	0	0	9		87	14	1.8	6	0	0.6	3	7	0
18-173	Lamb, shoulder, half bladeside, pot-roasted, lean	MAE	1	234	26.2	14.3	0	0		6.4		68	12	1.8	6	0	0.6	2	5	0
18-174	Lamb, shoulder, half bladeside, pot-roasted, lean and fat	MAE	1	324	23.5	25.6	0	0		12	0.43	71	12	1.6	6	8	0.6	2	5	0
18-175	Lamb, shoulder, half knuckle, braised, lean	MAE	1	212	25.1	12.4	0	0		5.4		76	10	1.6	6	0	0.6	2	2	0
18-176	Lamb, shoulder, half knuckle, braised, lean and fat	MAE	1	302	22.9	23.4	0	0		10.8		76	11	1.5	6	8	0.6	2	3	0
18-170	Lamb, shoulder, raw, lean and fat	MAE	1	235	17.6	18.3	0	0		8.5		63	6	1.1	3	11	0.4	2	4	0
18-171	Lamb, shoulder, raw, lean and fat, weighed with bone	MAE	0.8	188	14.1	14.6	0	0		6.8		50	5	0.9	2	9	0.3	1	3	0
18-179	Lamb, shoulder, whole, roasted, lean	MAE	1	218	27.2	12.1	0	0	0	5.5		80	8	1.8	6	0	0.8	2	4	0
18-180	Lamb, shoulder, whole, roasted, lean and fat	MAE	1	298	24.7	22.1	0	0	0	10.4	0.32	80	9	1.6	7	6	0.7	2	4	0
18-181	Lamb, shoulder, whole, roasted, lean and fat, weighed with bone	MAE	0.79	235	19.5	17.5	0	0		8.2		63	7	1.3	5	5	0.5	2	3	0
18-184	Lamb, stewing, pressure cooked, lean	MAE	1	248	28.7	14.8	0	0		6.5		65	31	1.9	6	0	0.6	3	2	0
18-185	Lamb, stewing, pressure cooked, lean and fat	MAE	1	291	25.7	20.9	0	0		9.6		63	27	1.7	6	5	0.6	3	2	0
18-182	Lamb, stewing, raw, lean and fat	MAE	1	203	22.5	12.6	0	0		5.9		66	25	1.2	4	10	0.4	2	2	0
18-183	Lamb, stewing, raw, lean and fat, weighed with bone	MAE	0.67	136	15.1	8.4	0	0		3.9		44	17	0.8	3	7	0.3	1	1	0
18-186	Lamb, stewing, stewed, lean	MAE	1	240	26.6	14.8	0	0	0	6.5		49	37	1.9	6	0	0.6	3	2	0
18-187	Lamb, stewing, stewed, lean and fat	MAE	1	279	24.4	20.1	0	0	0	9.2	0.35	50	33	1.7	6	0	0.6	2	2	0
19-601	Lancashire hotpot, homemade	MR	1	119	7.3	6.9	7.4	1.4	1.1	2.96		115	12	0.59	4	140	0.1	0.6	8	3
16-425	Langoustine, boiled	JK	0.57	86	19.7	0.8	0	0	0	0.15	0.17	216	125	1.68	139	0	0	2.5	5	0
17-010	Lard	OF	1	891	0	99	0	0	0	40.3	0.51	2	1	0.1	0	0		0	0	0
19-481	Lasagne, homemade	MR	1	180	9.6	9.6	15.2	2.8	1	4.18		235	104	0.8	15			0.8	9	2
19-482	Lasagne, homemade, with extra lean minced beef	MR	1	160	10.1	7	15.2	2.8	1	3.13		237	105	0.82	16			0.8	9	2
19-523	Lasagne, retail, reheated	MR	1	143	7.4	6.1	15.7	3	1.7	2.8	0.08	210	80	1				1	11	
15-186	Lasagne, spinach, wholemeal, homemade	DR	1	93	4.2	3.1	13	2.2		1.3		130	84	1.1	5	183	0.1	0.1	27	5
15-651	Lasagne, vegetable, retail	DR	1	117	4.8	5.3	13.4	4.4				210	73	0.8					6	
15-188	Lasagne, vegetable, wholemeal, homemade	DR	1	106	4.8	4.6	12.4	3		2.2		110	84	0.9		144	0.1	0.1	8	3
12-373	Lassi, sweetened	BN	1	65	2.6	0.9	12.3	11.9	0	0.59	0.01	45	92	0		9	0			
15-190	Laverbread	DR	1	52	3.2	3.7	1.6	0				560	20	3.5			0	0	47	5
15-813	Leeks in cheese sauce, made with semi-skimmed milk, homemade	DR	1	82	4	5.5	4.6	2.6	1.4	3.22		90	110	0.48		74	0	0.4	26	4
15-814	Leeks in cheese sauce, made with skimmed milk, homemade	DR	1	79	4	5	4.6	2.6	1.4	2.94		91	111	0.48		69	0	0.4	26	4
15-815	Leeks in cheese sauce, made with whole milk, homemade	DR	1	87	4	6	4.5	2.5	1.2	3.59		90	110	0.48		79	0	0.5	27	4
13-625	Leeks, boiled in unsalted water	DG	1	16	1.2	0.2	2.5	2.3	1.9	0.03		1	42	0.22	2	9	0	0	44	2
13-624	Leeks, raw	DG	0.66	23	1.5	0.2	4.1	3.8	2.8	0.04		0	52	0.42	2	3	0	0	33	3.1
13-626	Leeks, roasted in rapeseed oil	DG	1	41	1.7	1.9	4.5	4.2	3.1	0.15		0	58	0.47	2.466	4	0	0	17	2
19-602	Lemon chicken, homemade	MR	1	150	16.9	6.2	7.1	3.3	0	0.57		50	5	0.36	4	0	0.1	0	6	3
17-762	Lemon curd	SC	1	266	0.6	4.9	58.4	52.5		1.52	0.15	65	9	0.5		10	0.1	0	0	0
17-806	Lemon curd, homemade	S	1	350	4.2	16	50.7	50.7		9.1		168	24	0.67	22	210	1.2	0.9	14	9
14-277	Lemon juice, fresh	PE	1	7	0.3	0	1.6	1.6		0		1	7	0.1		2	0	0	13	36
14-278	Lemon juice, fresh, weighed as whole fruit	FC	0.35	2	0.1	0	0.6	0.6		0		0	2	0	0	1	0	0	5	13
14-337	Lemon peel	FA	1		1.5	0.3			10.6	0.1		6	130	0.8		5	0	0	11	130
16-380	Lemon sole, flesh only, grilled	JA	0.77	91	21.5	0.6	0	0	0	0.16	0.13	151	28	0.5	31	0	0	1.1	10	0
16-379	Lemon sole, flesh only, raw	JA	0.72	73	16.7	0.7	0	0	0	0.16	0.14	115	17	0.12	23	0	0	1	13	0
16-478	Lemon sole, flesh only, steamed	JA	1	95	21.7	0.9	0	0	0	0.21	0.18	150	23	0.16	30	0	0	1.3	17	0
16-496	Lemon sole, flesh only, steamed, weighed with bones and skin	JA	0.77	73	16.7	0.7	0	0	0	0.16	0.14	115	17	0.12	23	0	0	1	13	0
16-087	Lemon sole, goujons, baked	JA	1	187	16	14.6	14.7	0.9		0		200	49	0.9		10	0	1	11	0
17-179	Lemonade	PCA	1	22	0	0	5.8	5.8	0	0		7	5	0	0	0	0	0	0	0
17-807	Lemonade, homemade	PCC	1	63	0	0	16.7	16.7	0.1	0		1	4	0.5		0	0	0	1	4
14-130	Lemons, flesh only, raw, weighed with peel and pips	FA	0.64	9	0.5	0.2	1.4	1.4		0.1		2	17	0.3		1	0	0	7	34
14-129	Lemons, peeled, flesh only	FA	1	14	0.8	0.3	2.2	2.2		0.1		3	27	0.4		1	0	0	11	53
14-128	Lemons, whole, without pips	FA	0.99	19	1	0.3	3.2	3.2		0.1		5	85	0.5		3	0	0		58
15-200	Lentil and nut roast, homemade	DR	1	222	10.6	12.1	18.8	2.7		1.8		260	37	2.6		90	0	0	14	0
15-201	Lentil and nut roast, with egg, homemade	DR	1	218	10.8	12.1	17.6	2.6		1.9		250	39	2.6		97	0.1	0.2	15	0
15-817	Lentil and potato pie, homemade	DR	1	111	5.3	2.2	18.6	1.4		0.4		312	16	1.77			0.2	0	27	3
15-818	Lentil and rice roast, homemade	DR	1	131	5.1	1.8	25.2	1.1		0.19		126	20	1.38			0	0	15	0
15-819	Lentil and rice roast, with egg, homemade	DR	1	131	5.5	2.1	24.1	1.1		0.29		127	21	1.4			0.1	0.1	16	0
15-820	Lentil cutlets, fried in vegetable oil, homemade	DR	1	199	8.5	8.3	24.2	1.2		0.57		25	36	3.12		7	0	0	17	7
15-821	Lentil pie, homemade	DR	1	175	6.9	4.3	29.1	4.2		0.28		84	48	2.31			0	0	27	6
15-198	Lentil roast, homemade	DR	1	139	7.7	3	21.9	2.5		0.4		280	33	2.7		123	0	0	13	2
15-199	Lentil roast, with egg, homemade	DR	1	141	8.2	3.6	20.3	2.3		0.6		270	35	2.7		129	0.2	0.2	14	2
13-661	Lentils, green and brown, whole, dried, boiled in unsalted water	DB	1	92	7.8	0.7	14.5	0.2	7.4	0.1		0	21	2.11	1	0	0	0	152	0
13-089	Lentils, green and brown, whole, dried, raw	DB	1	297	24.3	1.9	48.8	1.2		0.2		12	71	11.1			0	0	110	0
13-658	Lentils, red, split, dried, boiled in unsalted water	DB	1	102	8.1	0.7	16.9	0.4	6.3	0		0	10	2.14	2	3	0	0	36	0
13-657	Lentils, red, split, dried, raw	DB	1	311	25.6	1.8	51.2	1.3	17.4	0.28		0	33	7	6	10	0	0	164	0
13-520	Lettuce, average, raw	DG	0.82	11	1.2	0.1	1.4	1.4	1.5	0.03		9	24	0.13	1	10	0	0	60	1
17-201	Lime juice cordial, diluted	PCC	1	22	0	0	6	6		0		2	2	0.1	0	0	0	0	0	0
17-200	Lime juice cordial, undiluted	PCC	1	112	0.1	0	29.8	29.8	0	0		8	9	0.3	0	0	0	0	0	0
14-279	Lime juice, fresh	FC	1	9	0.4	0.1	1.6	1.6		0		1	9	0		1	0	0		38
14-131	Limes, flesh only	FA	1	9	0.7	0.3	0.8	0.8		0.1		2	23	0.4		2	0	0	8	46
14-132	Limes, flesh only, weighed with peel and pips	FA	0.74	6	0.5	0.2	0.6	0.6		0		1	17	0.3		1	0	0	6	34
16-091	Ling, raw	JA		82	18.8	0.7	0	0				120	25	0.7		0	0	1		0
17-768	Liqueurs, cream	QI	1	305	3	13	21.8	21.8	0	8.2	0.06	89	18	0.1		205	0	0	0	0
17-244	Liqueurs, high strength	QI	1	314	0	0	24.4	24.4	0	0		6	0	0	0	0	0	0	0	0
17-245	Liqueurs, low-medium strength	QI	1	262	0	0	32.8	32.8	0	0		12	5	0.1		0	0	0	0	0
17-777	Liquorice allsorts	SEC	1	349	3.7	5.2	76.7	62.4		3.6	0.02	57	170	7.3		0	0	0	0	0
13-833	Liquorice powder	H	1		6.3	1.7							580	49.8		0	0	0	0	0
19-603	Liver and bacon, fried, homemade	MR	1	247	28.9	14.7	0	0	0			347	8	6.28		15760	0.8	66.6	166	15
19-604	Liver and onions, stewed, homemade	MR	1	142	14.7	6.9	5.4	4.3	1.5	1.34		53	25	5.4	6	11970	0.3	29.9	146	14
19-106	Liver sausage	MI	1	226	13.4	16.7	6	1		5.3		810	20	6		2600	0.6	10	36	0
18-410	Liver, calf, fried in corn oil	MG	1	176	22.3	9.6	0	0	0			70	8	12.2		25217	0.3	58	110	19
18-409	Liver, calf, raw	MG	1	104	18.3	3.4	0	0		1		71	6	11.5		18800	0.3	68	155	21
18-412	Liver, chicken, fried in corn oil	MG	1	169	22.1	8.9	0	0	0			79	9	11.3		10500		45	1350	23
18-411	Liver, chicken, raw	MG	1	92	17.7	2.3	0	0		0.7	0.11	76	8	9.2		9700	0.2	35	995	28
18-494	Liver, lamb, fried in corn oil	MG	1	237	30.1	12.9	0	0	0			82	8	7.7		19710	0.9	83	207	19
18-413	Liver, lamb, raw	MG	1	137	20.3	6.2	0	0		1.7	0.55	73	6	7.5	5	17300	0.5	54	205	19
18-415	Liver, ox, raw	MG	1	155	21.1	7.8	0	0		2.9		81	6	7	13	14500	1.1	110	330	23
18-416	Liver, ox, stewed	MG	1	198	24.8	9.5	3.6	0	0	3.5		110	11	7.8		17560	1.1	110	290	15
18-417	Liver, pig, raw	MG	1	113	21.3	3.1	0	0		1	0.15	82	5	13.9		17400	1.1	23	295	21
18-418	Liver, pig, stewed	MG	1	189	25.6	8.1	3.6	0	0	2.5		130	11	17		22600	1.1	26	110	9
16-332	Lobster, boiled	JK	1	103	22.1	1.6	0	0		0.2		330	62	0.8	100	0	0	3	9	0
16-343	Lobster, boiled, weighed with shell	JK	0.36	37	8	0.6	0	0		0.1		120	22	0.3	36	0	0	1	3	0
14-133	Loganberries, raw	FA	1	17	1.1	0	3.4	3.4				3	35	1.4		1	0	0	33	35
14-134	Loganberries, stewed with sugar	FA	1	50	0.8	0	12.5	12.5		0		2	27	1.1		1	0	0	5	21
14-135	Loganberries, stewed without sugar	FA	1	14	0.9	0	2.9	2.9		0		2	29	1.2		1	0	0	5	22
12-390	Lollies, containing ice-cream	BP	1	118	1.4	3.8	20.9	20.9	0	2.07		31	49	0.2	8	16	0.5	0.2	8	0
12-389	Lollies, with real fruit juice	BP	1	73	0.1	0.3	18.6	17.8	0			11	5	0	0	0	0	0		7
14-138	Longans, canned in syrup, drained	FA	0.45	67	0.4	0.3	17.1	17		0.1		53	7	0.7		0	0	0		68
14-139	Longans, canned in syrup, whole contents	FA	1	63	0.3	0.2	16.5	16.4		0		41	5	0.3		0	0	0		63
14-137	Longans, flesh only, dried	FA	1	286	4.9	0.4	72	71.5		0.1		48	45	5.4		0	0	0		28
14-140	Loquats, flesh only, raw	FA	0.63	28	0.7	0.2	6.3	6.3		0		1	20	0.4		86	0	0		3
13-271	Lotus tubers, raw	DG	0.85	51	2.1	0.1	11	5.5		0		29	27	1.2		0	0	0		35
17-761	Lucozade	PCA	1	60	0	0	16	11.1	0	0		26	3	0	0	139	0	0	1	8
19-136	Luncheon meat, Chinese, steamed	MI	1	288	11.9	22.3	10.5					680	8	1.2				1	1	
14-143	Lychees, flesh only, raw, weighed with skin and stone	FA	0.62	36	0.5	0.1	8.9	8.9		0		1	4	0.3		0	0	0		28
14-142	Lychees, raw, flesh only	FA	1	58	0.9	0.1	14.3	14.3		0		1	6	0.5		0	0	0		45
14-891	Macadamia nuts, salted	G	1	748	7.9	77.6	4.8	4		11.2		400	47	1.6		0	0	0		0
11-954	Macaroni cheese, homemade	AD	1	183	7.8	8.6	19.8	2.8	1.1	4.47	0.12	149	172	0.42	21			0.7	6	1
12-951	Macaroon, homemade	CDH	1	442	9.9	17.8	64	62		1.41		58	85	1.15	2	0	0	0.1	18	0
13-834	Mace, ground	H	1		6.7	32.4				9.5		80	250	13.9		80	0	0	0	0
16-394	Mackerel, flesh only, grilled	JC	1	283	20.3	22.4	0	0	0	5.1	4.83	163	17	1.28	35	61	8.5	9.1	1	0
16-479	Mackerel, flesh only, grilled, fillets weighed with bones and skin	JC	1	278	19.9	22	0	0	0	5	4.73	160	16	1.25	34	60	8.3	8.9	1	0
16-393	Mackerel, flesh only, raw	JC	0.62	233	18	17.9	0	0	0	3.85	4.05	153	20	0.98	29	54	8	8.8	1	0
16-414	Mackerel, flesh only, smoked	JC	0.91	301	21.1	24.1	0	0	0	5.04	5.57	746	33	1.13	28	36	8.2	10.2	4	0
17-651	Maltesers and similar products	SEA	1	476	7.6	23.3	63	55.5	1.7	14.16	0.06	156	266	2.02	53	48	0	1.3	14	0
14-145	Mammie apple, flesh only	FA	0.54	60	0.5	0.4	14.4	14.4				15	12	0.6		21	0	0		15
14-146	Mandarin oranges, canned in juice, whole contents	FA	1	32	0.7	0	7.7	7.7		0		6	17	0.5	0	16	0	0	12	20
13-273	Mango, unripe, green flesh, raw	DG	0.61	46	0.5	0.2	11.2	5.6		0.1		25	13	0.7		15	0	0		90
14-378	Mangoes, ripe, flesh only, raw	FA	1	48	0.7	0.6	10.7	10.4	1.1	0.15		4	15	0.12		116	0	0	24	26
14-379	Mangoes, ripe, flesh only, raw, weighed with skin and stone	FA	0.63	30	0.4	0.4	6.7	6.5	0.7	0.09		2	9	0.08		73	0	0	15	16
14-151	Mangosteen, flesh only	FA	0.24	73	0.6	0.5	16.4	16.1				1	14	0.3		0	0	0		3
13-835	Marjoram, dried	H	1	271	12.7	7	42.5					77	1990	82.7		805	0		0	0
17-078	Marmalade	SC	1	261	0.1	0	69.5	69.5	0.5	0		64	26	0.2	7	8	0	0	5	10
13-276	Marrow, boiled in unsalted water	DG	1	9	0.4	0.2	1.6	1.4		0		1	14	0.1		18	0	0	15	3
13-277	Marrow, parwal, raw	DG	0.95	14	1.6	0	2.1	0.8		0		4	26	0.5		30	0	0	29	18
13-274	Marrow, raw	DG	0.54	12	0.5	0.2	2.2	2.1		0		1	18	0.2		18	0	0	13	11
17-668	Mars bar and own brand equivalents	SEA	1	404	4.1	15.3	66.6	63.3	1.5	7.31	0.04	174	118	1.66		35	0.1	0	5	0
17-114	Marshmallows	SEC	1	327	3.9	0	83.1	64.5	0	0		29	4	0.3		0	0	0	0	0
14-893	Marzipan, homemade	GA	1	460	10.4	25.7	50.1	48.7		2.17		22	114	1.63	5	9	0.2	0.2	25	1
14-875	Marzipan, white and yellow, retail	GA	1	389	5.3	12.7	67.6	67.6	2.4	1.03	0.01	20	66	0.9	0	0	0	0	12	0
13-588	Matoki, boiled in unsalted water	DG	1	91	1.3	0.2	22.3	0.6		0.1		2	3	0.3		9	0	0	44	8
13-279	Matoki, raw	DG	0.53	90	1.2	0.2	22.3	0.9		0.1		2	5	0.3		9	0	0	73	14
17-809	Mayonnaise, homemade	WC	1	786	1.7	84.2	0.1	0.1	0	12.2		19	8	0.6	18		0.4	0.3	6	1
17-679	Mayonnaise, reduced fat	WCG	1	288	1	28.1	8.2	4.6	0	2.12			5	0.34	14		0	0.6	18	0
17-654	Mayonnaise, standard, retail	WCG	1	686	1.1	74.8	2.4	2.4	0	5.65	5.83	131	2	0.16	7	78	0	0.3	9	0
15-822	Mchicha, homemade	DR	1	73	3.6	4.7	4	3		0.35		171	215	3.82	4	681	0	0	69	17
19-605	Meat loaf, homemade	MR	1	213	16.6	10.9	12.7	1.5	0.4	4.01		154	41	1.83		15	0.8	1	8	0
19-326	Meat samosas, takeaway	MR	1	272	11.4	17.3	18.9	1.9		4.45	0.89	409	64	2.58		7	0.3	1	6	0
19-506	Meat spread	MI	1	192	15.7	13.4	2.3	0.2	2.2	5.5		580	15	4.7		0		3	6	0
19-613	Meatballs, pork and beef, in tomato sauce, homemade	MR	1	123	10	7.2	4.6	2.8	0.9	2.69		60	41	1.15	8	57	0.4	0.6	11	20
14-152	Medlars, flesh only	FA	0.81	42	0.5	0	10.6	10.6		0		6	30	0.5			0	0		2
14-826	Melon seeds	GA	1	583	28.5	47.7	9.9			12		99	71	7.6		0	0	0	58	0
14-339	Melon, Canteloupe-type, flesh only	FA	1	19	0.6	0.1	4.2	4.2	1.8	0		8	20	0.3	4	294	0	0	5	26
14-352	Melon, Canteloupe-type, flesh only, weighed whole	FA	0.59	12	0.4	0.1	2.5	2.5	1.1	0		5	12	0.2	2	174	0	0	3	15
14-353	Melon, Canteloupe-type, flesh only, weighed with skin	FA	0.66	13	0.4	0.1	2.8	2.8	1.2	0		5	13	0.2	3	194	0	0	3	17
14-354	Melon, flesh only, average	FA	1	24	0.5	0.1	5.5	5.5	1.3	0		17	13	0.23			0	0	7	16
14-355	Melon, flesh only, average, weighed whole	FA	0.62	15	0.3	0.1	3.5	3.5	0.8	0		11	8	0.14			0	0	4	10
14-356	Melon, flesh only, average, weighed with skin	FA	1	16	0.3	0.1	3.7	3.7	0.9	0		11	9	0.15			0	0	5	11
14-159	Melon, Galia, flesh only	FA	1	24	0.5	0.1	5.6	5.6		0		31	13	0.2			0	0	3	15
14-160	Melon, Galia, flesh only, weighed whole	FA	0.64	16	0.3	0.1	3.6	3.6		0		20	8	0.1			0	0	2	10
14-161	Melon, Galia, flesh only, weighed with skin	FA	0.68	16	0.3	0.1	3.8	3.8		0		21	9	0.1			0	0	2	10
14-357	Melon, Honeydew, flesh only, weighed whole	FA	0.58	17	0.3	0.1	4	4	0.4	0.02		6	3	0.1	0	1	0	0	1	5
14-358	Melon, Honeydew, flesh only, weighed with skin	FA	0.62	18	0.3	0.1	4.3	4.3	0.4	0.02		7	4	0.11	0	1	0	0	1	6
14-296	Melon, watermelon, flesh only	FA	1	31	0.5	0.3	7.1	7.1		0.1		2	7	0.3	0	19	0	0	2	8
14-309	Melon, watermelon, flesh only, weighed whole	FA	0.57	18	0.3	0.2	4	4		0		1	4	0.2	0	11	0	0	1	5
14-328	Melon, yellow flesh, flesh only	FA	0.58	29	0.5	0.1	6.8	6.8	0.7	0.03		11	6	0.18	0	1	0	0	13	8
12-517	Meringue, homemade	BR	1	385	6.3	0	96	96	0	0		113	13	0.19	2	0	0	0.2	3	0
12-585	Meringue, with cream, homemade	BR	1	331	2.9	24.2	27.2	27.2	0	15.14		45	38	0.05		264	0.2	0.2	5	1
15-628	Methi aloo, homemade	DR	1	142	2.7	10.4	10.1	1.5	2.9	1.06		537	70	1.69		139	0	0	24	4
11-1091	Milk bread, homemade	AF	1	289	8.8	7	50.8	2.1	2	2.47		76	131	1.39				0.3	55	1
12-513	Milk drink, fermented, with probiotics	BH	1	70	3	1.2	12.7	12.3	0.1	0.78		20								
17-733	Milk shake, powder	PAA	1	388	1.3	1.6	98.3	98.3	0			20	8		32		7.1	0	200	67
12-589	Milk shake, powder, made up with semi-skimmed milk	BH	1	70	3.3	1.7	11.2	11.2	0			41	112		31		0.5	0.8	22	7
12-590	Milk shake, powder, made up with skimmed milk	BH	1	59	3.3	0.3	11.3	11.3	0			43	117		30		0.5	0.8	22	6
12-591	Milk shake, powder, made up with whole milk	BH	1	86	3.3	3.5	11.1	11.1	0			40	112		31		0.5	0.8	21	7
12-512	Milk, 1% fat, pasteurised	BA	1	41	3.5	1	4.8	4.8	0	0.6	0.01	44	123	0.03	30	9	0	0.9	9	2
12-321	Milk, Channel Islands, whole, pasteurised	BAB	1	72	3.5	4.7	4.3	4.3	0	3.02	0.03	39	129	0	29	42	0.1	0.8	6	1
12-322	Milk, Channel islands, whole, summer	BAB	1	73	3.9	4.7	4.1	4.1	0	2.99		39	129	0	24	84	0.1	0.8	6	1
12-323	Milk, Channel islands, whole, winter	BAB	1	72	3.2	4.7	4.4	4.4	0	3.25		39	129	0	34	0	0.1	0.8	6	0
12-520	Milk, condensed, whole, sweetened	BAR	1	310	7.4	8	55.5	55.5	0	4.99		90	290	0.23	74	122	0	0.7	15	4
12-324	Milk, evaporated, light	BAR	1	107	7.8	4.1	10.3	10.3	0	2.5	0.04	115	260	0	47	53	3.1	0.2	8	1
12-522	Milk, evaporated, whole	BAR	1	166	8.4	9.4	12.7	12.7	0	5.9		180	290	0.26	11	122	2.7	0.1	11	1
12-535	Milk, flavoured, pasteurised, chocolate	BAR	1	72	3.6	1.5	11.7	11	0	0.99		45	115	0.62		21	0	0.1	2	0
12-326	Milk, flavoured, pasteurised, strawberry, banana	BAR	1	64	3.6	1.5	9.6	8.9	0	1.02	0.01	52	120	0.13		21	0	0.1	2	0
12-328	Milk, goats, pasteurised	BC	1	62	3.1	3.7	4.4	4.4	0	2.37	0.03	42	100	0.12		44	0.1	0.1	1	1
12-038	Milk, human, colostrum	BC	1	56	2	2.6	6.6	6.6		1.1		47	28	0.07		178		0.1	2	7
12-536	Milk, human, mature	BC	1	69	1.3	4.1	7.2	7.2	0	1.92	0.08	15	34	0.07	7	62		0	5	4
12-039	Milk, human, transitional	BC	1	67	1.5	3.7	6.9	6.9		1.5		30	25	0.07		91		0	3	6
12-313	Milk, semi-skimmed, pasteurised, average	BAH	1	46	3.5	1.7	4.7	4.7	0	1.07	0.01	43	120	0.02	30	20	0	0.9	9	2
12-418	Milk, semi-skimmed, pasteurised, summer and autumn	BAH	1	46	3.5	1.7	4.5	4.5	0	1.01		43	118	0.02	20	16	0	0.8	7	2
12-419	Milk, semi-skimmed, pasteurised, winter and spring	BAH	1	47	3.4	1.7	4.9	4.9	0	0.98		43	123	0.02	41	24	0	0.9	11	2
12-314	Milk, semi-skimmed, UHT	BAH	1	46	3.3	1.6	4.9	4.9	0	1.1		50	110	0.17	31	22	0	0.2	2	0
12-329	Milk, sheeps, raw	BC	1	93	5.4	5.8	5.1	5.1	0	3.58	0.06	44	170	0.03		83	0.2	0.6	5	5
12-521	Milk, skimmed, dried, fortified	BAR	1	348	36.1	0.6	52.9	52.9	0	0.4		550	1280	0.27	150	551	1.5	2.6	51	13
12-307	Milk, skimmed, pasteurised, average	BAE	1	34	3.5	0.3	4.8	4.8	0	0.13	0	44	125	0.03	30	1	0	0.8	9	1
12-308	Milk, skimmed, pasteurised, summer	BAE	1	32	3.5	0.2	4.4	4.4		0.1		49	133	0.06	21	0	0	0.8	3	1
12-309	Milk, skimmed, pasteurised, winter	BAE	1	32	3.5	0.2	4.2	4.2	0	0.1		42	124	0.01	31	1	0	0.7	14	1
12-554	Milk, skimmed, UHT	BAE	1	33	3.4	0.1	4.9	4.9	0			40	102	0	25	0	0	0.6	1	0
12-523	Milk, soya, non-dairy alternative to milk, sweetened, fortified	BC	1	43	3.1	2.4	2.5	2.2	0.5	0.38		56	130	0.31	1	0	0.8	0.4	9	1
12-524	Milk, soya, non-dairy alternative to milk, unsweetened, fortified	BC	1	26	2.4	1.6	0.5	0.2	0.5	0.24	0.12	0	120	0.43	1	0	0.8	0.4	14	0
12-596	Milk, whole, pasteurised, average	BAK	1	63	3.4	3.6	4.6	4.6	0	2.29	0.02	42	120	0.02	31	38	0	0.9	8	2
12-598	Milk, whole, pasteurised, summer and autumn	BAK	1	61	3.4	3.6	4.1	4.1	0	2.29	0.02	45	123	0.02	20	50	0	0.9	6	2
12-597	Milk, whole, pasteurised, winter and spring	BAK	1	64	3.3	3.6	5	5	0	2.29	0.02	40	116	0.02	41	28	0	0.8	9	2
12-320	Milk, whole, UHT	BAK	1	66	3.2	3.9	4.8	4.8	0	2.36	0.04	55	110	0.23	31	59	0	0.2	1	0
12-327	Milkshake, thick, takeaway	BAR	1	88	3.7	1.8	15.3	11.1	0	1.21	0.01	57	129	0	37	37	0	0.5	4	1
17-669	Milky Way and own brand equivalents	SEA	1	444	3.8	15.7	76.6	69.7	1	7.73	0.05	220	117	1.98		24	0.2	0	5	0
11-1092	Mince pies, homemade, individual	AP	1	436	4.2	23.5	55.5	29				162	71	0.95	3	0	0	0	6	1
11-848	Mince pies, retail	AS	1	377	3.8	14.9	60.7	35.5	2.6	5.97	0.44	101	66	1.2		28	0	0	14	0
17-765	Mincemeat	SC	1	274	0.6	4.3	62.1	62.1				18	35	0.6	7	2	0	0	8	0
17-852	Mincemeat, vegetarian, homemade	S	1	306	1.7	9.5	43.8	42.5		4.4		60	62	1.9		81	0	0		4
11-825	Minibreads, toasted, retail	AM	1	423	10.5	13.6	68.9	3.3	4.2	3.22	0.09	865	39	1.4	0	0	0	0	21	0
17-707	Mint sauce	WCN	1	101	1.6	0	21.5	21.5		0		480	120	7.4	0	0	0	0	0	0
17-811	Mint sauce, homemade	WC	1	85	0.8	0.1	19.4			0		5	39	1.73		22	0	0	19	5
13-837	Mint, dried	H	1	279	24.8	4.6	34.6					98	1370			800	0	0		0
13-836	Mint, fresh	H	1	43	3.8	0.7	5.3					15	210	9.5		123	0	0	110	31
13-886	Mixed curry spices	H	1		13.2	13.3						1154	490	32.33		1991	0	0	33	1
13-884	Mixed herbs, dried	H	1	261	12.1	8.5	36.3					81	1653	68.97		1350	0			43
17-059	Molasses	SC	1	266	0	0.1	68.8	59.4		0		37	210	4.7	0	0	0	0	0	0
16-093	Monkfish, flesh only, grilled	JA	1	96	22.7	0.6	0	0		0.1		26	12	0.5		0	0			0
16-094	Monkfish, flesh only, grilled, weighed with bones	JA	0.77	74	17.5	0.4	0	0		0.1		20	9	0.4		0	0			0
16-092	Monkfish, flesh only, raw	JA		66	15.7	0.4	0	0		0.1		18	8	0.3		0	0			0
11-912	Mooli paratha, homemade	AF	1	171	5.9	2.3	33.8	1.8	4.8	0.41		395	61	1.86				0	12	0
19-609	Moussaka, homemade	MR	1	128	8.5	8	4.5	2.7		3.39		72	64	0.9	12			0.8	9	3
19-507	Moussaka, retail, reheated	MR	1	140	8.3	8.3	8.6	2	1.9	2.9	0.29	280	75	0.6		79	0.3	1	8	
15-734	Moussaka, vegetable, homemade	DR	1	133	4.4	8.6	8.7	2.4		2.4		68	78	0.62	12	56	0.2	0.4	17	3
15-652	Moussaka, vegetable, retail	DR	1	98	5.9	4.9	8	4.5				210	76	1				0	12	
12-401	Mousse, chocolate, low fat	BR	1	123	5.5	3.7	18	15.8		2.54	0.01	69	126	1.21	66		0	0	0	0
12-402	Mousse, fruit	BR	1	143	4.5	6.4	18	18		4.11		62	120	0		39	0.1	0.2	6	0
11-781	Muesli, Swiss style, no added sugar or salt, unfortified	AI	1	357	9.8	5.9	70.7	13	8.5	1.19		66	78	2.67	19	0	0	0	45	0
11-780	Muesli, Swiss style, unfortified	AI	1	366	9.2	6.3	72.6	21.3	8.8	1.27	0.11	138	93	2.67	19	0	0	0	45	0
11-1094	Muffins, American style, chocolate chip, homemade	AN	1	384	6.3	17.5	53.6	28.2	1.3	10.37		263	138	1.34	17	130	0.4	0.5	9	1
11-737	Muffins, American, chocolate, retail	AN	1	436	5.5	25.4	49.5	30.9	1	4.83	1.92	396	70	3.02	15		0	0.4	9	0
11-738	Muffins, American, not chocolate, retail	AN	1	375	5	19.5	47.8	27.7	1.8	2.4	1.69	250	64	1.09		26	0	0.2	9	0
11-1095	Muffins, bran, homemade	AP	1	263	8.2	7	44.5	17.3	9.2	3.5		351	102	2.46	19	72	0.4	0.6	14	1
11-541	Muffins, English style, white	AP	1	223	10	1.9	44.2	3.4	2.6	0.38		431	123	1.3		65	0	0	41	0
11-542	Muffins, English style, white, toasted	AP	1	261	11.3	2.7	51	3.8	3	0.43		493	141	1.49		74	0	0	47	0
14-168	Mulberries, whole fruit, raw	FA	1	36	1.3	0	8.1	8.1				2	36	1.6		2	0	0	33	19
14-169	Mulberries, whole fruit, stewed with sugar	FA	1	65	1	0	16.2	16.2		0		1	28	1.3		2	0	0	5	11
14-170	Mulberries, whole fruit, stewed without sugar	FA	1	30	1.1	0	6.9	6.9		0		1	30	1.4		2	0	0	5	12
16-096	Mullet, Grey, flesh only, grilled	JA	1	150	25.7	5.2	0	0		1.4		84	35	1.3	250	61				0
16-095	Mullet, Grey, flesh only, raw	JA	0.5	115	19.8	4	0	0		1.1		65	27	1	190	47				0
16-097	Mullet, Grey, grilled, weighed with bones and skin	JA	0.55	82	14.1	2.9	0	0		0.8		46	19	0.7	140	34				0
16-099	Mullet, Red, flesh only, grilled	JA	1	121	20.4	4.4	0	0				110	77	0.4	13	0	0.9	2	10	0
16-100	Mullet, Red, flesh only, grilled, weighed with bones and skin	JA	0.47	57	9.6	2.1	0	0				50	36	0.2	6	0	0.4	1	5	0
16-098	Mullet, Red, flesh only, raw	JA	0.23	109	18.7	3.8	0	0				91	66	0.3	11	0	0.8	2	11	0
17-416	Mushroom, dried	DI	1	159	21.8	6	4.8	3.6		1.2		60	73	7.3	36		0	0	0	0
13-288	Mushrooms, Chinese, dried, raw	DG	1	284	10	1.8	59.9					38	76	11.7	18	0	0	0	30	0
13-289	Mushrooms, Jew's ear, tender, dried, raw	DG	1	279	6.9	1	62.4					63	210	56.1		3	0	0		0
13-290	Mushrooms, Jew's ear, tender, dried, soaked, raw	DG	1	29	0.7	0.7	5.7					1	23	5.1		2	0	0		0
13-291	Mushrooms, Jew's ear, tough, dried, raw	DG	1	325	4.8	2	68.7					130	230	21.5		0	0	0		0
13-292	Mushrooms, Jew's ear, tough, dried, soaked, raw	DG	1	76	1.1	0.2	15.1					35	53	6.8		0	0	0		0
13-293	Mushrooms, oyster, raw	DG	0.7	8	1.6	0.2	0	0		0		77	29	1.9		0	0	0		0
13-295	Mushrooms, shiitake, cooked	DG	1	55	1.6	0.2	12.3			0.1		4	3	0.4		0	0	0		0
13-294	Mushrooms, shiitake, dried, raw	DG	1	296	9.6	1	63.9			0.2		13	11	1.7		0	0	0		0
13-546	Mushrooms, white, fried in corn oil	DG	1	106	1.4	11	0.4	0.4	1	1.6		6	4	0.31	3	0	0	0	26	1
13-507	Mushrooms, white, fried in rapeseed oil	DG	1	106	1.4	11	0.4	0.4	1	0.75		6	4	0.3	3	0	0	0	26	1
13-545	Mushrooms, white, fried in salted butter	DG	1	106	1.4	11	0.4	0.4	1	7.36		150	11		11	174	0.1	0	11	1
13-505	Mushrooms, white, raw	DG	0.96	7	1	0.2	0.3	0.3	0.7	0.04		4	3	0.21	2	0	0	0	40	1
13-506	Mushrooms, white, stewed in unsalted water	DG	1	9	1.4	0.3	0.1	0	2.6	0.08		3	3	0.32	2	0	0	0	15	0
16-411	Mussels in white wine sauce, cooked	JM	0.57	82	9.7	3.2	3.7	0.8	0	1.26	0.26	608	68	1.46	282	11	0	9.4	26	0
16-390	Mussels, purchased cooked	JM	1	104	17.7	2.2	3.5	0	0	0.34	0.54	401	40	3.25	247	117	0	10.6	25	0
16-497	Mussels, raw	JM	0.32	74	12.1	1.8	2.5	0	0	0.4		290	38	2.53	140		0	19	37	0
13-297	Mustard and cress, raw	DG	1	13	1.6	0.6	0.4	0.4		0		19	50	1		215	0	0	60	33
13-299	Mustard leaves, boiled in unsalted water	DG	1	17	2	0.2	1.9	0.5		0		16	80	0.8		56	0	0		26
13-298	Mustard leaves, raw	DG		27	2.5	0.3	3.6	0.8		0		25	130	2.1		83	0	0		71
17-362	Mustard powder	WY	1	452	28.9	28.7	20.7			1.5		5	330	9.5			0	0	0	0
13-839	Mustard seeds	H	1		24.9	28.8				1.5		5	520	18.5		6	0	0	0	0
17-363	Mustard, powder, made up	WY	1	226	14.5	14.4	10.4			0.8		3	170	4.8			0	0	0	0
17-364	Mustard, smooth	WY	1	139	7.1	8.2	9.7	7.8		0.5		2950	70	2.9			0	0	0	0
17-365	Mustard, wholegrain	WY	1	140	8.2	10.2	4.2	3.9		0.6		1620	120	2.8			0	0	0	0
14-380	Nectarines, flesh and skin, raw	FA	1	43	1	0.3	9.8	9.8	1.3	0.02		0	7	0.2	3	26	0	0	8	3
14-381	Nectarines, flesh and skin, raw, weighed with stones	FA	0.92	40	0.9	0.3	9	9	1.2	0.02		0	6	0.18	3	24	0	0	7	3
11-719	Noodles, egg, dried, raw	AD	1	338	12	2	72.6	1.7		0.31	0.04	500	73	2.65	6	11	0.2	0	19	0
11-941	Noodles, egg, fine, dried, boiled in unsalted water	AD	1	129	4.7	0.8	27.5	0	2.3	0.12	0.02	109	33	0.85	0	0	0.1	0	5	0
11-1096	Noodles, egg, fried with spring onions, homemade	AD	1	244	5	12.2	30.5	0.2		0.88		120	39	1.06	0	6	0.1	0	6	1
11-724	Noodles, egg, medium, dried, boiled in unsalted water	AD	1	166	5.8	1	35.7	0	3	0.15	0.02	141	43	1.11	0	0	0.1	0	6	0
11-942	Noodles, egg, thick, dried, boiled in unsalted water	AD	1	143	5	0.9	30.7	0	2.6	0.13	0.02	121	37	0.95	0	0	0.1	0	5	0
11-725	Noodles, rice, fine, dried, boiled in unsalted water	AD	1	89	1.9	0.2	21.3	0	1.1	0.05	0	4	22	0.1	3	0	0	0	3	0
17-814	Nougat, homemade	SEC	1	413	5.2	10.2	80	79.6	1.1	1.61		115	33	0.96		27	0.6	0.5		0
15-216	Nut and rice roast, mixed nuts with egg, homemade	DR	1	333	12.1	21.9	23.5	2.7		3.5		420	49	1.7	10	16	0.1	0.2	24	0
15-215	Nut and rice roast, mixed nuts, homemade	DR	1	346	12	22.6	25.2	2.9		3.5		440	48	1.7	6	2	0	0	24	0
15-218	Nut and seed roast, mixed nuts and sunflower seeds with egg, homemade	DR	1	335	13	23.9	18.1	2.7		3.4		300	65	2.4	10	19	0.2	0.2	23	0
15-217	Nut and seed roast, mixed nuts and sunflower seeds, homemade	DR	1	349	12.9	24.9	19.6	2.9		3.4		310	65	2.4	6	3	0	0	23	0
15-220	Nut and vegetable roast, mixed nuts with egg, homemade	DR	1	304	11.3	21.2	18.3	3.6		3.3		290	60	1.8	10	146	0.1	0.2	24	1
15-219	Nut and vegetable roast, mixed nuts, homemade	DR	1	314	11.1	21.9	19.6	3.8		3.2		300	60	1.7	6	142	0	0	24	2
15-208	Nut croquettes, fried in sunflower oil, homemade	DR	1	351	9.3	26.2	21.6	2.5		3.6		220	59	2	5	1	0	0	15	1
15-209	Nut croquettes, fried in vegetable oil, homemade	DR	1	351	9.3	26.2	21.6	2.5		3.4		220	59	2	6	1	0	0	15	1
15-210	Nut cutlets, retail, fried in sunflower oil	DR	1	289	4.8	22.3	18.7	1.3		2.5		210	84	1.3		87	0	0	9	1
15-211	Nut cutlets, retail, fried in vegetable oil	DR	1	289	4.8	22.3	18.7	1.3		2.4		210	84	1.3		87	0	0	9	1
15-212	Nut cutlets, retail, grilled	DR	1	212	5.1	13	19.9	1.4		1.4		220	89	1.4		92	0	0	10	1
15-643	Nut roast, homemade	DR	1	335	13.2	23.5	18.8	4.1		3.63		154	76	2.07	8	3	0	0	89	0
15-214	Nut roast, mixed nuts with egg, homemade	DR	1	338	13.3	24.7	16.9	3		3.9		330	61	1.9	11	18	0.2	0.2	26	0
15-221	Nut, mushroom and rice roast, homemade	DR	1	260	7.8	15.3	24.3	2.8		2.2		290	32	1.3	4	134	0	0	20	1
13-877	Nutmeg, ground	H	1		5.8	36.3		28.5	20.8	25.9		16	180	3		10	0	0	76	3
14-880	Nuts, mixed	GA	1	581	23.8	49.1	11.6	5.6		7.72		5	94	2.93	16	0	0	0	93	0
11-1100	Oatcakes, homemade	AM	1	411	9.5	15.9	61.4	0.3	6.8	6.76		175	45	3.16	4	115	0.1	0	28	0
11-823	Oatcakes, plain, retail	AM	1	453	9.3	20	62.8	3.2	9.4	5.67	0.23	796	57	3.82	1	0	0	0	26	0
16-259	Octopus, raw	JM	0.79	83	17.9	1.3	0	0		0.3			33	1.2	20	5	0			0
17-031	Oil, coconut	OC	1	899	0	99.9	0	0	0	86.5	0	0	0	0	0	0	0	0	0	0
17-488	Oil, cod liver	OC	1	899	0	99.9	0	0	0	21.1	24.4	0	0	0	0	18000	210	0	0	0
17-033	Oil, corn	OC	1	899	0	99.9	0	0	0	14.4	0.9	0	0	0.1	0	0	0	0	0	0
17-034	Oil, cottonseed	OC	1	891	0	99	0	0		26.1	0.1	0	0	0	0	0	0	0	0	0
17-035	Oil, evening primrose	OC	1	899	0	99.9	0	0	0	7.8		0	0	0	0	0	0	0	0	0
17-036	Oil, grapeseed	OC	1	899	0	99.9	0	0	0	11.1		0	0	0	0	0	0	0	0	0
17-037	Oil, hazelnut	OC	1	899	0	99.9	0	0		7.8	0.1	0	0	0	0	0	0	0	0	0
17-038	Oil, olive	OC	1	899	0	99.9	0	0	0	14.3	0.7	0	0	0.4	0		0	0	0	0
17-039	Oil, palm	OC	1	899	0	99.9	0	0	0	47.8	0.3	0	0	0.4	0	0	0	0	0	0
17-040	Oil, peanut (groundnut)	OC	1	899	0	99.9	0	0	0	20	0	0	0	0	0	0	0	0	0	0
17-041	Oil, rapeseed	OC	1	899	0	99.9	0	0	0	6.6	9.6	0	0	0.1	0	0	0	0	0	0
17-042	Oil, safflower	OC	1	899	0	99.9	0	0		9.7	0.1	0	0	0	0	0	0	0	0	0
17-043	Oil, sesame	OC	1	898	0.2	99.7	0	0	0	14.6	0.3	2	10	0.1	0	0	0	0	0	0
17-044	Oil, soya	OC	1	899	0	99.9	0	0	0	15.6	7.3	0	0	0.1	0	0	0	0	0	0
17-045	Oil, sunflower	OC	1	899	0	99.9	0	0	0	12	0.1	0	0	0.1	0	0	0	0	0	0
17-686	Oil, vegetable, average	OC	1	899	0	99.9	0	0	0	6.6	9.6	0	0	0.1	0	0	0	0	0	0
17-047	Oil, walnut	OC	1	899	0	99.9	0	0	0	9.1	11.5	0	0	0	0	0	0	0	0	0
17-048	Oil, wheatgerm	OC	1	899	0	99.9	0	0		18.6	5.3	0	0	0	0	0	0	0	0	0
15-824	Okra with tomatoes and onion, Greek, homemade	DR	1	180	2.8	16.7	5	4.2		2.53		8	149	1.16		93	0	0	43	13
15-825	Okra with tomatoes and onion, West Indian, homemade	DR	1	98	3	7.7	4.7	4		0.74		25	158	1.36		109	0	0	45	13
13-652	Okra, boiled in unsalted water	DG	1	16	1.8	0.2	1.9	1.4	3.1	0.07		5	93	0.39		77	0	0	46	16
13-300	Okra, raw	DG	0.74	31	2.8	1	3	2.5		0.3		8	160	1.1		85	0	0	88	21
13-302	Okra, stir-fried in corn oil	DG	1	269	4.3	26.1	4.4	3.6		3.3		13	220	1.5		94	0	0	83	21
14-340	Olives, green, in brine, drained, flesh and skin	FA	1	103	0.9	11	0	0		1.7		1330	61	1		30	0	0	0	0
14-359	Olives, green, in brine, drained, flesh and skin, weighed with stones	FA	0.8	82	0.7	8.8	0	0		1.4		1064	49	0.8		24	0	0	0	0
12-947	Omelette, cheese, homemade	CD	1	268	15.9	22.7	0	0	0	9.55		337	280	1.11	39	204	1.9	2.3	29	0
12-956	Omelette, curried, homemade	CDE	1	370	8.4	36	3.5	1.4		20.52		384	78	4.48	46	462	2.2	1.7	24	0
12-946	Omelette, plain, homemade	CD	1	191	10.9	16.4	0	0	0	3.22		136	41	1.53	44	109	2.8	2.3	28	0
12-957	Omelette, Spanish, homemade	CD	1	112	5.6	7.6	5.9	3.2		1.19		55	29	1.04	19	80	1.1	0.9	26	29
17-815	Onion sauce, made with semi-skimmed milk, homemade	WCD	1	88	3	4.7	9	4.8	1	1.88		65	96	0.21	21			0.6	7	2
17-816	Onion sauce, made with skimmed milk, homemade	WCD	1	80	3.1	3.8	9	4.8	1	1.25		66	99	0.22	21			0.5	7	2
17-817	Onion sauce, made with whole milk, homemade	WCD	1	91	3.3	5.5	7.8	4.8	0.7	2.68		59	108	0.16	26			0.7	6	2
13-589	Onions, baked	DG	1	43	1.2	0.2	9.9	7.7	2.7	0		4	37	0.37	2	2	0	0	11	3
13-500	Onions, boiled in unsalted water	DG	1	25	0.7	0.3	5.4	4.2	2.3	0		2	25	0.29	2	1	0	0	8	4
13-590	Onions, dried, raw	DG	1	309	8.8	1.2	70.2	54.4	19.3			100	263	2.63	16	15	0	0		33
13-611	Onions, fried in butter	D	1	95	1.2	5.3	11.2	8.6	3	3.5			41	0.42	6			0	7	3
13-592	Onions, fried in corn oil	DG	1	95	1.2	5.3	11.2	8.6	3	0.74		4	41	0.42	2	2	0	0	7	3
13-593	Onions, fried in lard	DG	1	95	1.2	5.3	11.2	8.6	3	2.08		3	30	0.3	2	2	0	0	7	3
13-591	Onions, fried in rapeseed oil	DG	1	95	1.2	5.3	11.2	8.6	3	0.34		4	41	0.42	2	2	0	0	7	3
13-501	Onions, fried in sunflower oil	DG	1	95	1.2	5.3	11.2	8.6	3	0.62		4	41	0.42	2	2	0	0	7	3
13-309	Onions, pickled, drained	DG	0.58	24	0.9	0.2	4.9	3.5	1.6	0		450	22	0.2	3	2	0	0	14	0
13-499	Onions, raw	DG	0.9	35	1	0.1	8	6.2	2.2	0		3	30	0.3	2	2	0	0	11	3
14-330	Orange juice, ambient, UHT	FC	1	34	0.6	0	8.5	8.5	0	0		3	12	0.07	1	7	0	0	32	31
14-329	Orange juice, chilled	FC	1	36	0.9	0	8.6	8.6	0	0		1	8	0.07	1	7	0	0	22	40
14-369	Orange juice, freshly squeezed	FC	1	33	0.6	0	8.1	8.1		0		2	12	0.3	1	9	0	0	28	48
14-370	Orange juice, freshly squeezed, weighed as whole fruit	FC	0.46	15	0.3	0	3.7	3.7	0	0		1	5	0.1	1	4	0	0	13	22
16-199	Orange roughy, raw	JC		126	14.7	7	0	0		0.3		77	12	0.3						0
14-327	Oranges, flesh only	FA	0.71	36	0.8	0.2	8.2	8.2	1.2	0.05		1	24	0.11	1	9	0	0	33	52
14-360	Oranges, flesh only, weighed with peel and pips	FA	0.71	27	0.8	0.2	5.8	5.8	1.2	0.04		0	17	0.08	1	7	0	0	23	37
13-878	Oregano, dried, ground	H	1		9	4.3		4.1	42.5	1.55		25	1597	36.8		170	0	0	237	2
13-891	Oregano, fresh	H	1		1.8	0.9		0.8	8.6	0.23		5	323	7.43		34	0	0	48	45
14-177	Ortaniques, flesh only	FA	0.73	49	1	0.2	11.7	11.7		0		5	41	0.4	2	20	0	0	31	50
17-818	Ovaltine powder, made up with semi-skimmed milk	PAA	1	81	3.9	1.7	13.4	9.5	0.5	1.11		51	196	1.57			0.6	1	28	10
17-819	Ovaltine powder, made up with skimmed milk	PAA	1	70	3.9	0.4	13.5	9.6	0.5	0.27		53	200	1.58			0.6	1	28	9
17-820	Ovaltine powder, made up with whole milk	PAA	1	96	3.8	3.4	13.3	9.4	0.5	2.19		51	196	1.57			0.6	1	25	6
17-734	Ovaltine, powder	PAA	1	358	7.3	1.9	83.1	48.3	4.3	1.4		120	800	14		800	5	2.5	200	80
18-420	Oxtail, meat only, stewed with added salt	MG	1	243	30.5	13.4	0	0				190	14	3.8		0	0	2	9	0
50-494	Oxtail, meat only, stewed, weighed with fat and bones	MG	0.37	92	11.6	5.1	0	0				72	5	1.4		0	0	1	3	0
18-419	Oxtail, raw	MG	0.38	171	20	10.1	0	0		4.2		110	9	2.7		0	0	3	7	0
16-260	Oysters, raw	JM	1	65	10.8	1.3	2.7	0		0.2	0.37	510	140	5.7	60	75	1	17		0
16-261	Oysters, raw, weighed with shells	JM	0.14	9	1.5	0.2	0.4	0		0	0	71	19	0.8	8	11	0.1	2		0
13-516	Pak choi, steamed	DG	1	14	1.5	0.1	1.9	1.5	2	0.02		39	73	0.96	1	55	0	0	80	15
15-620	Pakora, vegetable, takeaway and restaurant	DR	1	293	8.4	22	16.5	1.5	3.3	3.73		479	46	2.45		22	0	0	34	1
15-826	Pakora/bhajia, aubergine, fried in vegetable oil, homemade	DR	1	294	7.9	22.5	17.2	2.1		1.63		18	27	1.13		22	0	0	36	2
15-827	Pakora/bhajia, cauliflower, fried in vegetable oil, homemade	DR	1	320	9.2	23.9	18.2	2.8	4.7	1.71		22	32	1.24		14	0	0	48	27
15-828	Pakora/bhajia, onion, fried in vegetable oil, homemade	DR	1	270	11.2	14.7	24.6	3.4	5.7	1.09		15	44	1.55		15	0	0	48	2
15-829	Pakora/bhajia, potato and cauliflower, fried in vegetable oil, homemade	DR	1	325	8.6	22.3	23.9	2	4	1.77		6	34	1.46		2	0	0	36	8
15-830	Pakora/bhajia, potato, carrot and pea, fried in vegetable oil, homemade	DR	1	355	12.5	22.7	28.9	1.9	6.1	1.67		17	35	1.64		141	0	0	53	2
15-831	Pakora/bhajia, potato, fried in vegetable oil, homemade	DR	1	315	9.2	19.6	28.4	1.4	5	1.41		24	27	1.24		19	0	0	37	6
15-832	Pakora/bhajia, spinach, fried in vegetable oil, homemade	DR	1	360	14.6	22.2	30	1.9		1.65		91	91	2.44		220	0	0	74	6
15-653	Pakora/bhajia, vegetable, retail	DR	1	238	6.4	14.7	21.4	2.4		1		430	99	3.7		161	0	0	30	7
11-1101	Pakoras, homemade	AT	1	173	8.1	8.1	19.7	2.1		0.66		63	54	1.5		124	0	0	41	6
11-922	Pancakes (served with crispy duck), pancakes only, takeaway	AT	1	305	7.8	7.9	53.3	5.2				121	101	1.59						0
11-959	Pancakes, savoury, made with semi-skimmed milk, homemade	AT	1	203	6.9	8.4	26.6	3.8	1.1	1.95		53	127	0.79	30	31	0.4	1	10	2
11-1102	Pancakes, savoury, made with skimmed milk, homemade	AT	1	193	6.9	7.3	26.7	3.9	1.1	1.22		55	131	0.79	30	17	0.4	1	12	0
11-1103	Pancakes, savoury, wholemeal, made with whole milk, homemade	AT	1	209	7.6	10.1	23.4	4	2.9	2.87		53	109	0.94	31	46	0.4	1	13	1
15-645	Pancakes, stuffed with vegetables, homemade	DR	1	113	4.1	4.2	15.8	4.4	1.2	0.95		29	74	0.8	16	39	0.2	0.5	12	4
15-833	Pancakes, stuffed with vegetables, wholemeal, homemade	DR	1	115	4.4	5	14.2	4.5	2.1	1.39		29	66	0.87	17	46	0.2	0.5	14	3
11-1143	Pancakes, sweet, made with semi skimmed milk, homemade	AS	1	234	6.3	7.4	37.9	17	1	1.22		51	116	0.78	27	17	0.4	0.9	11	0
11-1141	Pancakes, sweet, made with skimmed milk, homemade	AS	1	234	6.3	7.4	37.9	17	1	1.22		51	116	0.78	27	17	0.4	0.9	11	0
11-1142	Pancakes, sweet, made with whole milk, homemade	AS	1	254	6.3	9.7	37.8	16.9	1	2.67		49	113	0.77	27	42	0.4	0.9	10	1
16-432	Pangasius, flesh only, baked	JA	1	109	21.8	2.3	0	0	0	0.72	0.03	299	14	0.13	2	0	2	1.4	12	0
16-433	Pangasius, flesh only, poached	JA	1	102	20.5	2.2	0	0	0	0.68	0.03	280	13	0.12	2	0	1.9	1.4	14	0
16-382	Pangasius, flesh only, raw	JA	1	74	14.9	1.6	0	0	0	0.49	0.02	204	10	0.09	3	0	1.4	1	10	0
11-998	Papadums, takeaway	AF	1	501	11.5	38.8	28.3	0	6.3	7.95	2.33			4.44			0	0	23	0
14-390	Papaya, flesh only, raw	FA	1	44	0.7	0.6	9.5	9.5	1.8	0.19		14	21	0.22	0	78	0	0	1	68
14-397	Papaya, flesh only, raw, weighed with skin and pips	FA	0.6	27	0.4	0.4	5.7	5.7	1.1	0.11		8	13	0.13	0	47	0	0	1	41
13-311	Papaya, unripe, green flesh, raw	DG	0.68	27	0.9	0.1	5.5			0		15	33	0.6		1	0	0		31
13-879	Paprika	H	1		14.1	12.9		10.3	34.9	2.14		68	229	21.14		4926	0	0	49	1
11-1104	Paratha, homemade	AF	1	333	7.8	14.4	45.8	0.7	4.9	8.51		118	21	1.5	6	169	0.1	0	14	0
16-101	Parrot fish, raw	JA	0.65	83	19.9	0.4	0	0		0.1		82	45	1				3		0
13-845	Parsley, dried	H	1	181	15.8	7	14.5	12.4				180	1080	41.5		3625	0	0		120
13-844	Parsley, fresh	H	0.8	34	3	1.3	2.7	2.3				33	200	7.7		673	0	0	170	190
13-631	Parsnip, boiled in unsalted water	DG	1	66	1.2	0.7	14.7	4.3	2.6	0.12		3	34	0.44	4	5	0	0	49	10
13-312	Parsnip, raw	DG	0.72	64	1.8	1.1	12.5	5.7	4.7	0.2		10	41	0.6		5	0	0	87	17
13-632	Parsnip, roasted in rapeseed oil	DG	1	158	2.4	4.5	28.8	8.4	5.1	0.37		6	67	0.86	7	10	0	0	96	20
18-381	Partridge, meat only, roasted	MCI	1	212	36.7	7.2	0	0		1.9		100	46	7.7						0
18-382	Partridge, meat only, roasted, weighed with bone	MCI	0.6	127	22	4.3	0	0		1.1		60	28	4.6						0
14-285	Passion fruit juice	FC	1	47	0.8	0.1	10.7	10.7		0		19	7	0.5		135	0	0		21
14-178	Passion fruit, flesh and pips	FA	1	36	2.6	0.4	5.8	5.8		0.1		19	11	1.3		125	0	0		23
14-179	Passion fruit, flesh and pips, weighed with skin	FA	0.61	22	1.7	0.2	3.5	3.5		0		12	7	0.8		77	0	0		14
11-734	Pasta and sauce mixes, dried, raw	AD	1	358	12.8	4.9	70	8.1	4.5	2.25	0.07	1165	78	1.73	11	37	0.2	0	42	0
11-717	Pasta shapes, coloured, flavoured, dried, raw	AD	1	341	11	1.6	75.4	2.3	5.5	0.23	0.04	8	41	1.66	0	12	0	0	26	0
19-611	Pasta with ham and mushroom sauce, homemade	MR	1	132	5.7	5.3	16.2	1	1.2	3.18		96	73	0.45	0	72	0	0.3	11	0
19-483	Pasta with meat and tomato sauce, homemade	MR	1	140	6.6	4.1	20.4	1.9	2.1	1.41		90	24	0.81	4	25	0.1	0.3	6	0
11-729	Pasta, egg, fresh, filled with cheese and tomato, boiled in unsalted water	AD	1	193	8.7	5.9	28.1	0.2	2.3	3.12	0.04	210	115	0.69	8		0.3	0	10	0
11-728	Pasta, egg, fresh, filled with cheese only, boiled in unsalted water	AD	1	216	10.5	6.7	30.2	2.2	2.2	3.54	0.05	242	124	0.74	18	81	0.3	0	10	0
11-731	Pasta, egg, fresh, filled with green vegetables/herbs and cheese, boiled in unsalted water	AD	1	195	8.7	5.8	28.7	0.1	1.6	3.22	0.06	239	110	0.77	18	79	0.2	0	12	0
11-732	Pasta, egg, fresh, filled with meat, boiled in unsalted water	AD	1	200	10.1	4.7	31.3	1	1.9	1.81	0.04	298	69	0.94	8	24	0.3	0	24	0
11-730	Pasta, egg, fresh, filled with mushrooms, boiled in unsalted water	AD	1	173	8.1	4.3	27.1	0.7	1.9	2.27	0.03	212	85	0.85	11	0	0	0	10	0
11-726	Pasta, egg, fresh, raw	AD	1	282	10.6	2.9	57	2.1	3.3	0.71	0.04	24	28	1.48	9	17	0.3	0	18	0
11-715	Pasta, egg, white, dried, raw	AD	1	365	12.9	3.6	74.8	2.1	3.9	0.89	0.04	51	36	1.75	12	16	0.3	0	35	0
11-727	Pasta, egg, white, tagliatelle, fresh, boiled in unsalted water	AD	1	152	5.8	1.6	30.6	0	2	0.38	0.02	9	29	0.6	8	8	0.1	0	6	0
11-450	Pasta, plain, fresh, boiled	AD	1	159	6.6	1.5	31.8	0.6		0.28	0.02	16	37	0.8	36	0	0	0	4	0
11-736	Pasta, ravioli, meat filling, canned in tomato sauce	AD	1	77	2.3	1.4	14.8	3.4	1.1	0.46	0.02	260	14	0.8	0	13	0	0	3	0
11-735	Pasta, spaghetti, canned, in tomato sauce	AD	1	72	2.1	0.3	16.2	5.5	0.9	0.05	0.01	190	13	0.57	0	15	0	0	4	0
11-1129	Pasta, white, dried, boiled in unsalted water	AD	1	169	5.5	0.8	37.2	1.1	2.5	0.11	0.02	1	12	0.78	0	0	0	0	9	0
11-716	Pasta, white, dried, raw	AD	1	343	11.3	1.6	75.6	2.1		0.23	0.04	2	24	1.59	0	0	0	0	19	0
11-722	Pasta, white, spaghetti, dried, boiled in unsalted water	AD	1	141	4.4	0.6	31.5	1	1.7	0.09	0.01	3	27	0.63	0	0	0	0	8	0
11-721	Pasta, white, twists, fusilli, dried, boiled in salted water	AD	1	150	5	0.7	32.9	0.6	2.6	0.11	0.02	174	25	0.71	4	0	0	0	5	0
11-720	Pasta, white, twists, fusilli, dried, boiled in unsalted water	AD	1	146	4.8	0.4	32.9	0.6	2.6	0.06	0.01	5	25	0.71	4	0	0	0	5	0
11-723	Pasta, wholewheat, spaghetti, dried, boiled in unsalted water	AD	1	134	5.2	1.1	27.5	0	4.2	0.17		5	31	1.48	0	0	0	0	8	0
11-718	Pasta, wholewheat, spaghetti, dried, raw	AD	1	329	12.6	2.5	68.3	3.9	11.7	0.4		3	39	3.25	0	0	0	0	29	0
15-835	Pastichio	DR	1	150	7	6.3	17.2	2.8		3.71		89	83	1.39		91	0.2	0.4	11	7
11-230	Pastries, Asian	AP	1	538	6.3	39.1	43	22.6				190	160	0.9				0		0
11-844	Pastries, chocolate eclairs, cream filled, retail	AP	1	387	6.1	28.5	28.2	24	1.4	13.59	0.74	125	83	1.8	12	255	0.3	0.3	11	0
11-1064	Pastries, chocolate eclairs, fresh, homemade	AP	1	381	4.1	24.7	38	26		13.23		86	39	0.86				0.6	8	0
11-843	Pastries, cream filled, retail	AP	1	415	3.3	27.4	41.4	27.3	2.9	16.05	0.25	205	68	0.47	10	206	0	0.2	6	1
11-841	Pastries, Danish, retail	AP	1	446	4.9	29.2	43.6	17.3	2.1	11.83	0.67	233	52	0.82	0	205	0	0.1	21	0
11-842	Pastries, Greek, baklava, retail	AP	1	456	6.7	25.1	54.1	29	2	9.65	0.2	163	48	1.63					9	
11-992	Pastry, cheese, shortcrust, homemade	AO	1	491	13.2	32.4	39.2	0.5	1.9	20.16		394	303	1.04	19	385	0.3	0.9	13	0
11-1049	Pastry, choux, cooked, homemade	AO	1	313	8.4	18.1	31.1	0.2	1.5	5.82		204	57	1.41				1.1	12	0
11-1048	Pastry, choux, uncooked, homemade	AO	1	203	5.5	11.8	20.2	0.2	1	3.78		132	37	0.92		14		0.7	16	0
11-856	Pastry, filo, retail, cooked	AO	1	363	10	3.8	77.1	3.1	4.5	0.42	0.2	460	141	1.94	0	0	0	0	15	0
11-855	Pastry, filo, retail, uncooked	AO	1	278	7.6	2.9	58.9	2.4	3.4	0.32	0.15	350	108	1.48	0	0	0	0	11	0
11-1139	Pastry, flaky, cooked, homemade	AO	1	540	5.7	37.4	48.3	0.6	2.4	23.46		326	65	1.15	17	472	0.4	0.1	5	1
11-1140	Pastry, flaky, uncooked, homemade	AO	1	409	4.3	28.3	36.6	0.5	1.8	17.76		247	49	0.87	13	357	0.3	0.1	7	1
11-854	Pastry, flaky/puff, retail, cooked	AO	1	486	6.7	33.2	42.8	1.9	3.5	15.92	0.46	427	98	1.44	0	0	0	0	0	0
11-852	Pastry, flaky/puff, retail, uncooked	AO	1	384	5.3	26.2	33.7	1.5	2.8	12.56	0.37	337	77	1.14	0	0	0	0	0	1
11-1052	Pastry, shortcrust, cooked, homemade	AO	1	509	6.6	29.9	57.1	0.6	2.8	18.62		258	74	1.36	13	373	0.3	0.1	6	0
11-853	Pastry, shortcrust, retail, cooked	AO	1	547	6.9	37.9	47.5	1	4.1	14.1	1.25	271	97	1.2	0	0	0	0	8	0
11-851	Pastry, shortcrust, retail, uncooked	AO	1	453	5.7	31.4	39.4	0.9	3.4	11.68	1.04	224	80	0.99	0	0	0	0	6	1
11-1017	Pastry, shortcrust, uncooked, homemade	AO	1	435	5.7	25.5	48.8	0.5	2.4	15.93		222	64	1.18	12	319	0.3	0.1	10	0
11-961	Pastry, wholemeal, cooked, homemade	AO	1	487	8.3	30	48.9	1.2	7.1	18.36		257	29	1.73	13	369	0.3	0.1	9	0
11-1010	Pastry, wholemeal, uncooked, homemade	AO	1	421	7.2	25.9	42.3	1	6.1	15.86		222	25	1.5	12	320	0.3	0.1	16	0
15-646	Pasty, vegetable, homemade	DR	1	301	4.2	19.1	30	1.8	2.8	7.08		138	62	0.8	0	120	0	0	13	5
15-836	Pasty, vegetable, wholemeal, homemade	DR	1	272	4.9	15.2	30.7	1.9		9.2		131	28	1.07	7	305	0.2	0.1	14	5
19-317	Pate, liver	MI	1	349	12.6	32.7	1.2	0.4	0.6	9.5	0.24	750	16	5.9		7322	1.2	8	99	
19-145	Pate, meat, reduced fat	MI	1	191	18	12	3	1.3	0.8	3.5	0.11	710	14	6.4		5930		12	31	18
16-451	Pate, tuna	JR	1	312	16.2	26.8	1.5	0.4	0.7	3.9		390	12	0.8	17			3	4	1
13-315	Patra leaves, raw	DG	1	39	4	1.5	2.6	2.2		0.3		1	160	1.5		1065	0	0	39	140
12-475	Pavlova, toffee/chocolate, no fruit	BR	1	370	3.8	19.7	47.4	45.3	1.1	10.83	0.15	67	44	0.53		163	0	0	8	0
12-552	Pavlova, with fruit and cream	BR	1	244	2.7	8.3	42.2	41	1.9	4.56		41	26	0.25		82		0	10	5
12-594	Peach melba, homemade	BP	1	170	1.7	10.5	18.1	14.9		6.65		40	45	0.28		86	0.1	0.3	6	3
14-188	Peaches, canned in juice, whole contents	FA	1	39	0.6	0	9.7	9.7		0		12	4	0.4		11	0	0	2	6
14-189	Peaches, canned in syrup, whole contents	FA	1	55	0.5	0	14	14		0		4	3	0.2		13	0	0	7	5
14-312	Peaches, flesh and skin, raw, weighed with stone	FA	0.9	30	0.9	0.1	6.8	6.8		0		1	6	0.4	3	17	0	0	3	28
14-299	Peaches, raw, flesh and skin	FA	1	33	1	0.1	7.6	7.6		0		1	7	0.4	3	19	0	0	3	31
17-116	Peanut brittle, homemade	SEC	1	483	8.6	19	73.8	71.8		5.3		110	32	1.1	8	41	0	0	36	0
14-892	Peanut butter, smooth	GA	1	607	22.8	51.8	13.1	6.7	6.6	12.78	0	350	37	2.1		0	0	0	53	0
14-882	Peanuts and raisins	GA	1	436	15.4	25.9	37.5	34		4.9		28	54	3.07		1	0	0	66	0
14-878	Peanuts, dry roasted	GA	1	590	25.7	49.8	10.3	3.8	7.6	8.9		790	52	2.1	19	0	0	0	44	0
14-877	Peanuts, kernel only, plain, unsalted	GA	1	564	25.8	46	12.5	6.2		8.66	0.35	2	60	2.5	20	0	0	0	110	0
14-886	Peanuts, kernel only, plain, weighed with shells	GA	0.69	389	17.7	31.8	8.6	4.3		5.98		1	41	1.7	14	0	0	0	76	0
14-894	Peanuts, raisins and chocolate chips	GA	1	445	12.4	25.4	44.4	42				45	96	2.87		19	0	0.5	48	0
14-834	Peanuts, roasted and salted	GA	1	602	24.7	53	7.1	3.8	8	9.5		400	37	1.3	19	0	0	0	52	0
14-361	Pears, average, flesh and skin, raw, weighed with core and stalk	FA	0.85	37	0.3	0.1	9.2	9.2	2.3	0.01		1	6	0.12	1	2	0	0	5	3
14-365	Pears, average, raw, flesh only	F	1	44	0.3	0.1	11.3	11.3	2.7	0.01		1	7	0.14	1	3	0	0	6	3
14-367	Pears, average, stewed with sugar	F	1	72	0.2	0.1	18.8	18.8	2.1	0.01		1	6	0.13	1	2	0	0	1	2
14-368	Pears, average, stewed without sugar	F	1	38	0.3	0.1	9.8	9.8	2.3	0.01		1	6	0.12	1	3	0	0	5	3
14-197	Pears, canned in juice, whole contents	FA	1	33	0.3	0	8.5	8.5		0		3	6	0.2	0	0	0	0	4	3
14-196	Pears, dried	FA	1	207	1.6	0.5	52.4	52.4				15	55	1	5	15	0	0	0	0
14-205	Pears, Nashi, flesh and skin, raw	FA	1	29	0.3	0.1	7.1	7.1		0		6	5	0.1	1	0	0	0	3	4
14-206	Pears, Nashi, flesh and skin, raw, weighed with core	FA	0.89	26	0.3	0.1	6.3	6.3		0		5	4	0.1	1	0	0	0	3	4
14-321	Pears, raw, flesh and skin	FA	0.85	43	0.3	0.1	10.9	10.9	2.7	0.01		1	7	0.14	1	2	0	0	6	3
14-366	Pears, raw, flesh only, peeled, weighed with skin and core	F	0.7	31	0.2	0.1	7.9	7.9	1.9	0.01		1	5	0.1	1	2	0	0	4	2
13-439	Peas, boiled in unsalted water	DF	1	79	6.7	1.6	10	1.2	5.6	0.3		0	19	1.5	2	42	0	0	27	16
13-564	Peas, canned in water, re-heated, drained	DF	0.67	59	5.3	0.9	8	1.7	5.3	0.2		0	30	1.9		89	0	0	25	1
13-131	Peas, dried, boiled in unsalted water	DF	1	109	6.9	0.8	19.9	0.9		0.3		13	24	1.4	2	13	0	0		0
13-130	Peas, dried, raw	DF	1	303	21.6	2.4	52	2.4		0.4		38	61	4.7	7	41	0	0		0
13-536	Peas, frozen, boiled in unsalted water	DF	1	70	5.5	0.7	11.2	5.9	5.5	0.14		4	37	1.82	2	46	0	0	31	12
13-528	Peas, frozen, microwaved	DF	1	71	5.7	0.9	10.8	6.6	5.6	0.17		4	36	1.75	2	48	0	0	60	17
13-527	Peas, frozen, raw	DF	1	68	5.3	0.7	10.7	5.7	5.3	0.13	0.06	4	36	1.75	2	44	0	0	50	22
13-641	Peas, mange-tout, boiled in unsalted water	DF	1	32	3.3	0.4	4.2	3.7	1.6	0.08		1	45	0.83	8	27	0	0	12	6
13-122	Peas, mange-tout, raw	DF	0.92	32	3.6	0.2	4.2	3.4				2	44	0.8		115	0	0	10	54
13-642	Peas, mange-tout, stir-fried in rapeseed oil	DF	1	69	2.8	4.9	3.6	3.2	1.4	0.3		1	38	0.7	6	23	0	0	10	5
13-562	Peas, marrowfat, canned, re-heated, drained	DF	0.62	87	6.9	0.8	13.8	0.9	5	0.1		160	26	1.5		10	0	0	11	0
13-563	Peas, mushy, canned, re-heated	DF	1	81	5.8	0.7	13.8	1.7	3.1	0.1		220	14	1.3		0	0	0		0
13-438	Peas, raw	DF	0.37	83	6.9	1.5	11.3	2.3	5.3	0.56	0.04	1	21	2.8	2	50	0	0	62	24
13-142	Peas, split, dried, boiled in unsalted water	DF	1	126	8.3	0.9	22.7	0.9		0.2		14	11	1.7		8	0	0		0
13-141	Peas, split, dried, raw	DF	1	328	22.1	2.4	58.2	1.9		0.4		38	33	5.4		24	0	0		0
13-594	Peas, sugar-snap, boiled in unsalted water	DG	1	33	3.1	0.3	4.7	3.4				4	41	0.6		30	0	0	4	18
13-143	Peas, sugar-snap, raw	DF	0.93	34	3.4	0.2	5	3.7				4	54	0.8		33	0	0	7	32
14-837	Pecan nuts, kernel only	GA	1	689	9.2	70.1	5.8	4.3		5.7		1	61	2.2		8	0	0	39	0
14-838	Pecan nuts, kernel only, weighed with shells	GA	0.49	337	4.5	34.3	2.8	2.1		2.8		0	30	1.1		4	0	0	19	0
14-338	Peel, mixed	FA	1	287	0.3	0.9	74.1	51.2	4.5			280	130	1.3		0	0	0		0
13-880	Pepper, black	H	1		10.4	3.3		0.6	25.3	1.39		20	443	9.71		55	0	0	17	0
13-525	Pepper, capsicum, red, boiled in unsalted water	DG	1	17	0.8	0.1	3.4	3.3	2.4	0.03		0	7	0.35	3	103	0	0	26	89
13-524	Pepper, capsicum, red, raw	DG	0.84	21	0.8	0.2	4.3	4.2	2.2	0.05		1	7	0.39	3	97	0	0	75	126
13-537	Pepper, capsicum, yellow, boiled in unsalted water	DG	1	26	0.9	0.3	5.3	5.1	2.4	0		1	8	0.55	3	26	0	0	21	77
13-526	Pepper, capsicum, yellow, raw	DG	0.84	23	0.8	0.2	4.6	4.4	2.2	0		1	7	0.48	3	22	0	0	30	121
13-847	Pepper, cayenne, ground	H	1	318	12	17.3	31.7			2.6		30	150	34.1		6135	0	0	0	0
13-881	Pepper, white	H	1		10.4	2.1			26.2	0.63		5	270	14.3		0	0	0	10	21
17-830	Peppermint creams, homemade	SEC	1	366	0.7	0	96.9	95.9	0	0		23	2	0.46	0	0	0	0	1	0
17-117	Peppermints	SEC	1	393	0.5	0.7	102.7	102.7	0			9	7	0.2		0	0	0	0	0
13-316	Peppers, capsicum, chilli, green, raw	DG	0.9	20	2.9	0.6	0.7	0.7				7	30	1.2		29	0	0	29	120
13-317	Peppers, capsicum, chilli, red, raw	DG	0.87	26	1.8	0.3	4.2	4.2		0		12	16	1		685	0	0	23	225
13-548	Peppers, capsicum, green, boiled in unsalted water	DG	1	18	1	0.5	2.6	2.3		0.1		4	9	0.4	1	40	0	0	19	69
13-318	Peppers, capsicum, green, raw	DG	0.84	15	0.8	0.3	2.6	2.4		0.1		4	8	0.4	1	44	0	0	36	120
15-837	Peppers, green, stuffed with rice, homemade	DR	1	77	1.7	1.9	14.4	5.5		0.19		7	16	0.55	1	40	0	0	17	39
15-852	Peppers, green, stuffed with vegetables, cheese topping, homemade	DR	1	80	2.6	5.6	5.2					45	53	0.43		58	0			31
19-632	Peppers, stuffed with beef, rice and vegetables, homemade	MR	1	99	6.2	4.3	9.2	2.5		1.78		52	19	0.9	4	33	0.2	0.4	13	26
15-838	Pesto sauce, homemade	DR	1	501	19	46.2	2.4			12.26		291	487	2.26		273	0.1	1.4		4
17-622	Pesto, green	WC	1	420	5.6	42.5	3.9	2.3		6.5	0.17	840	209	1.05	4	197	0.7	0	16	0
17-623	Pesto, red	WC	1	317	5	30.6	5.9	5.2	3.3	4.68	0.12	770				337				0
18-383	Pheasant, meat only, roasted	MCK	1	220	27.9	12	0	0	0	4.1		66	28	2.2				3	20	0
18-384	Pheasant, meat only, roasted, weighed with bone	MCK	0.52	114	14.5	6.2	0	0		2.1		34	15	1.1				1	10	0
14-207	Physalis, fruit only	FA	0.87	53	1.8	0.2	11.1	11.1		0		1	10	2		240	0	0		49
17-702	Piccalilli	WCN	1	84	1	0.5	17.6	14.8		0.1		740	16	0.6			0	0		0
17-718	Pickle, sweet	WCG	1	111	0.6	0.1	28	24.6	1.2	0		1130	15	0.6		42	0	0	0	0
11-1024	Pie, apple, one crust, homemade	AS	1	198	1.8	9.2	29	18	2.1	3.38		66	27	0.37	3	0	0	0	2	7
11-1025	Pie, apple, pastry top and bottom, homemade	AS	1	268	2.9	15.2	32.1	13.6	2.4	5.63		109	41	0.54	2	0	0	0	2	6
11-920	Pie, apple, pastry, double crust, deep filled, retail	AS	1	256	3.3	10.9	38.5	18				163	45	0.3			0	0		
11-921	Pie, apple, pastry, double crust, retail	AS	1	245	3.8	12.9	30.3	7	2.6	4.04	0.49	158	66	0.34		38	0	0	3	37
11-1026	Pie, apple, wholemeal, one crust, homemade	AS	1	190	2.3	7.7	29.9	18	2.8	4.6		65	11	0.52	6	92	0.1	0	5	7
11-1027	Pie, apple, wholemeal, pastry top and bottom, homemade	AS	1	254	3.6	12.7	33.6	13.7	3.7	7.68		108	15	0.78	7	154	0.1	0	8	5
12-394	Pie, banoffee	BR	1	319	3.8	20	32.9	20.9	1.8	11.2		164	84	0.34		117		0.3	5	
18-505	Pie, beef, puff or shortcrust pastry, family size, retail	MR	1	220	8.9	13	18.1	1.2	2	5.53	0.24	332	41	1.1	3	7	0	0.4	3	
18-506	Pie, beef, puff or shortcrust pastry, individual, retail	MR	1	292	9.2	17.7	25.5	1.2	2.1	7.9	0.21	346	49	1.17	3		0	1.2	2	
12-560	Pie, cheese and potato, homemade	BV	1	132	5	7.2	12.6	1.5	1.1	3.25		113	92	0.39				0.6	17	6
19-559	Pie, chicken and mushroom, single crust, homemade	MR	1	202	13.6	10.4	14.3	2	1	4.35		101	67	0.45		30	0.1	0.3	9	1
19-515	Pie, chicken, individual, baked	MI	1	288	9	17.7	24.6	1.6	1.7	7		270	60	0.8		0		0	8	
19-575	Pie, Cottage, homemade	MR	1	126	6.3	6.3	10.4	1.6	1.3	2.36		155	17	0.59	6			0.5	12	5
19-494	Pie, Cottage/Shepherd's, reheated	MR	1	111	4.5	5.4	11.9	1.6	1.2	2.4	0.06	240	20	0.7		35	0.1	1	14	1
16-460	Pie, fish, white fish, homemade	JR	1	101	8.6	2.1	12.7	1.5	1	0.8		56	36	0.28				0.8	14	6
16-410	Pie, fish, white fish, retail, baked	JR	1	124	6.6	4.8	14.4	1.8	2.1	2.55	0.12	254	86	0.35	33	84	2.8	1.3	9	2
11-847	Pie, fruit, individual, retail	AS	1	361	3.1	13.7	60	31	4.3	4.87	0.46	115	33	0.62		0	0	0	6	8
11-1007	Pie, fruit, one crust, homemade	AS	1	190	2.1	9.1	26.7	15.7		3.3		66	46	0.48	0	15	0	0	2	5
11-1073	Pie, fruit, pastry top and bottom, blackcurrant, homemade	AS	1	264	3.2	15.1	31	12.5		5.6		109	68	1.11		8	0	0		72
11-1008	Pie, fruit, pastry top and bottom, homemade	AS	1	262	3.1	15.1	30.4	12		5.61		109	56	0.6	0	11	0	0	2	4
11-1075	Pie, fruit, wholemeal, one crust, homemade	AS	1	182	2.5	7.6	27.6	15.8		4.55		66	30	0.63		106	0.1	0	6	5
11-1074	Pie, fruit, wholemeal, pastry top and bottom, blackcurrant, homemade	AS	1	250	3.9	12.5	32.5	12.6		7.65		108	42	1.36		162	0.1	0		72
11-1076	Pie, fruit, wholemeal, pastry top and bottom, homemade	AS	1	253	4	13.9	30	12.1		4.23		165	29	1.3		64	0.6	0	17	3
11-1077	Pie, fruit, wholemeal, with pie filling, homemade	AS	1	261	4	13.6	32.7	8.1	3.2			139	29	1.3		170	0.1	0	9	3
11-1078	Pie, fruit, with pie filling, homemade	AS	1	277	3.2	16.4	31.1	8.1	1.8			139	57	1.04		2	0	0	2	3
19-058	Pie, game, homemade	MI	1	381	12.2	22.5	34.7	3.4		7.9		430	64	2.1	8	625	0.9	3	75	1
11-548	Pie, lemon meringue, retail	AS	1	251	2.9	8.5	43.5	29.3		3.09		113	38	0.03	8	48	0	0	6	5
15-816	Pie, lentil and cheese, homemade	DR	1	182	11	9.3	14.5	1.5		3.84		173	143	2.35			0	0.4	62	0
15-839	Pie, Quorn and vegetable	DR	1	174	7.6	10.4	13.2	3.4	3.4	4.88		218		0.57				0.5	8	2
15-840	Pie, spinach, homemade	DR	1	177	6.2	13.3	8.6	2.6		5.62		327	194	1.8		388	0.2	0.2	45	10
19-629	Pie, steak and kidney, double crust, homemade	MR	1	305	14.6	18.1	22.2	0.9	1.8	8.53		263	53	2.48		17		3	3	2
19-557	Pie, steak and kidney, single crust, homemade	MI	1	243	17	13.1	15.3	0.6	1.2	6.06		209	38	2.81		23		4	2	1
19-639	Pie, turkey, single crust, homemade	MR	1	205	13.8	10.4	14.9	2.4	1.5	4.33		108	70	0.68		157	0.1	0.7	12	3
15-647	Pie, vegetable, homemade	DR	1	160	2.9	9.4	17.1	2.8		2.59		107	39	0.72		221	0	0	35	9
15-841	Pie, vegetable, wholemeal, homemade	DR	1	151	3.4	7.8	18	3		4.67		106	23	0.87		315	0.1	0	39	8
18-385	Pigeon, meat only, roasted	MCM	1	187	29	7.9	0	0				92	32	7.2				8	8	0
18-386	Pigeon, meat only, roasted, weighed with bone	MCM	0.47	88	13.6	3.7	0	0				43	15	3.4				4	4	0
15-842	Pilaf, rice with spinach, homemade	DR	1	104	3.7	1.9	17.8	1.6		0.28		105	132	1.93	5	440	0	0	44	10
15-843	Pilaf, rice with tomato, homemade	DR	1	147	2.9	2.6	27.9	0.9	0.7	0.35		326	8	0.67	5	9	0	0	6	3
15-845	Pilau, egg and potato, brown rice, homemade	DR	1	117	4.7	2.8	19.5	1.6	1.4	0.6		29	29	1.09		20	0.5	0.3	13	6
15-844	Pilau, egg and potato, homemade	DR	1	124	4.4	2.5	22.4	1.4	1	0.54		30	30	0.84	13	20	0.5	0.3	13	6
15-846	Pilau, mushroom, homemade	DR	1	138	2.5	3.5	23.9	0.8	0.7	2		2	9	0.66	4	42	0	0	5	0
16-461	Pilau, prawn, homemade	JR	1	149	5.2	3.2	24.8	0.8	0.6	1.86		60	18	0.85	9	37	0	0.2	4	0
12-472	Pilau, vegetable, homemade	DR	1	112	3.3	1.5	22.6	0.3	2.2	0.34		170	16	0.47	4		0.1	0	8	0
14-839	Pine nuts, kernel only	GA	1	688	14	68.6	4	3.9		4.6		1	11	5.6		2	0	0		0
14-286	Pineapple juice, unsweetened	PE	1	41	0.3	0.1	10.5	10.5	0	0		8	8	0.2	0	1	0	0	8	11
14-211	Pineapple, canned in juice, whole contents	FA	1	47	0.3	0	12.2	12.2		0		1	8	0.5	0	2	0	0	1	11
14-212	Pineapple, canned in syrup, whole contents	FA	1	64	0.5	0	16.5	16.5		0		2	6	0.2	0	2	0	0	1	13
14-396	Pineapple, dried	FA	1	303	3.3	0.7	75.7	75.7	8	0		0	96	1.07	0	20	0	0	0	0
14-376	Pineapple, flesh only, raw	FA	1	45	0.5	0.1	11.4	11.4	1.2	0		0	14	0.16	0	3	0	0	12	53
14-377	Pineapple, flesh only, raw, weighed with skin and top	FA	0.43	20	0.2	0.1	5	5	0.5	0		0	6	0.07	0	1	0	0	5	23
11-1105	Pinni, homemade	AP	1	527	5.4	31.4	59.5	40.9		15.46		4	37	1	11	314	0.3	0	11	0
14-840	Pistachio nuts, kernel only, roasted and salted	GA	1	601	17.9	55.4	8.2	5.7	7.4	7.4		530	110	3		22	0	0	58	0
14-841	Pistachio nuts, kernel only, roasted and salted, weighed with shells	GA	0.55	331	9.9	30.5	4.6	3.2		4.1		290	61	1.7		12	0	0	32	0
11-1016	Pizza base, raw	AE	1	290	7.8	4.8	57.5	3.4	2.5			400	86	1.55				0	8	0
11-936	Pizza, cheese and tomato, retail	A	1	272	12.2	9.8	36.1	3.9	2.9	4.12	0.33	397	217	1.09	17	134	0	0.4	4	2
11-1012	Pizza, chicken topped, retail	AE	1	246	13.4	8.3	31.3	2.1	2.7			380	217	1.3				0.4	9	3
11-1011	Pizza, fish topped, takeaway	AE	1	226	13.3	7.5	28	2		3.24	0.19	400	173	1.2	59			1.1	5	2
11-1013	Pizza, ham and pineapple, retail	AE	1	260	13.5	8.6	34.4	3.1	2.5			400	221	1.3				0.5	6	0
11-1015	Pizza, meat topped, retail and takeaway	AE	1	255	13.2	10.3	29.1	1.8	2	3.95	0.27	440	203	1.2				0.8	7	0
15-255	Pizza, tomato, homemade	DR	1	193	3.3	10.6	22.6	3		1.5		340	41	1	4	63	0	0	22	5
11-1014	Pizza, vegetarian, retail and takeaway	AE	1	216	10.8	6.9	29.6	2.4	3.1			330	196	1.17	34	61		0	7	4
16-434	Plaice, flesh only, baked	JA	1	99	21.3	1.6	0	0	0	0.28	0.29	191	22	0.13	40	0	0	1.5	12	0
16-381	Plaice, flesh only, raw	JA	0.72	76	16.4	1.2	0	0	0	0.22	0.22	147	17	0.1	31	0	0	1.3	12	0
16-435	Plaice, flesh only, steamed	JA	1	91	19.5	1.4	0	0	0	0.26	0.27	175	21	0.12	37	0	0	1.5	14	0
16-480	Plaice, flesh only, steamed, fillets weighed with bones and skin	JA	0.74	68	14.5	1.1	0	0	0	0.19	0.2	130	15	0.09	27	0	0	1.1	11	0
16-498	Plaice, in batter, fried in blended oil	JA	1	257	15.2	16.8	12	0		1.8		210	73	0.5	16		0		27	0
16-499	Plaice, in batter, fried in retail blend oil	JA	1	257	15.2	16.8	12	0	0.5	8.66		210	73	0.5	16	0	0		27	0
16-500	Plaice, in batter, fried in sunflower oil	JA	1	257	15.2	16.8	12	0	0.5	8.66		210	73	0.5	16	0	0		27	0
16-403	Plaice, in breadcrumbs, baked	JA	1	243	14.4	11.6	21.5	1.3	1.5	1.23	0.76	275	61	0.77	16		0	1.6	9	0
13-324	Plantain, boiled in unsalted water, flesh only	DG	1	112	0.8	0.2	28.5	5.5		0.1		4	5	0.5		58	0	0	22	9
13-323	Plantain, green flesh, raw	DG	0.65	117	1.1	0.3	29.4	5.7		0.1		4	9	0.5		60	0	0	22	15
13-569	Plantain, ripe, fried in rapeseed oil	DG	1	267	1.5	9.2	47.5	11.5		0.69		3	6	0.8			0	0	37	12
14-316	Plums, average, flesh and skin, stewed with sugar, weighed with stones	FA	0.95	67	0.5	0.1	17	17		0		2	11	0.34	0	50	0	0	1	3
14-315	Plums, average, flesh and skin, stewed without sugar	FA	1	30	0.5	0.1	7.3	7.3		0		2	11	0.33	0	53	0	0	1	3
14-317	Plums, average, flesh and skin, stewed without sugar, weighed with stones	FA	0.95	29	0.5	0.1	6.9	6.9		0		2	10	0.31	0	50	0	0	1	3
14-314	Plums, average, stewed with sugar, flesh and skin	FA	1	70	0.5	0.1	17.9	17.9		0		2	12	0.36	0	53	0	0	1	3
14-372	Plums, dessert, flesh and skin, raw	FA	1	41	0.6	0.3	9.7	9.7	1.3	0.02		0	6.55	0.12	0	16	0	0	1.3	1.4
14-374	Plums, dessert, flesh and skin, raw, weighed with stones	FA	0.97	40	0.6	0.2	9.4	9.4	1.3	0.02		0	6	0.12	0	15	0	0	1	1
14-220	Plums, Victoria, flesh and skin, raw	FA	1	39	0.6	0.1	9.6	9.6		0		2	11	0.4	0	49	0	0	3	6
14-221	Plums, Victoria, flesh and skin, raw, weighed with stones	FA	0.94	37	0.5	0.1	9	9		0		2	10	0.4	0	46	0	0	3	6
14-222	Plums, Victoria, stewed without sugar	FA	1	34	0.5	0.1	8.3	8.3		0		2	10	0.3	0	11	0	0	2	4
14-223	Plums, Victoria, stewed without sugar, weighed with stones	FA	0.95	33	0.5	0.1	7.9	7.9		0		2	9	0.3	0	11	0	0	2	4
14-224	Plums, yellow, flesh and skin, raw	FA	1	25	0.5	0.1	5.9	5.9		0		1	7	0.2	0	21	0	0	3	5
14-225	Plums, yellow, flesh and skin, raw, weighed with stones	FA	0.96	24	0.5	0.1	5.7	5.7		0		1	7	0.2	0	20	0	0	3	5
11-905	Polenta, hydrated, raw	AT	1	68	1.9	0.4	15.2	0	1.7	0.05	0.01	541	6	0.13	0	0	0	0	5	0
16-436	Pollock, Alaskan, flesh only, baked	JA	1	124	28.2	1.2	0	0	0	0.24	0.25	117	21	0.31	97	0	0	3.6	7	0
16-378	Pollock, Alaskan, flesh only, raw	JA	1	72	16.4	0.7	0	0	0	0.14	0.14	68	12	0.18	56	0	0	2.3	5	0
16-437	Pollock, Alaskan, flesh only, steamed	JA	1	120	27.4	1.2	0	0	0	0.23	0.24	114	20	0.3	94	0	0	3.9	9	0
14-341	Pomegranate juice drink	FC	1	44	0.2	0	11.6	11.6	0	0		1	3	0.2		6	0	0		30
14-226	Pomegranate, flesh and pips	FA	1	51	1.3	0.2	11.8	11.8		0		2	12	0.7		5	0	0		13
14-227	Pomegranate, flesh and pips, weighed with skin	FA	0.65	33	0.9	0.1	7.7	7.7				1	8	0.5		4	0	0		8
14-228	Pomelo, flesh only	FA	1	30	0.6	0.2	6.8	6.8		0		1	27	0.3		4	0	0	26	45
14-229	Pomelo, flesh only, weighed with peel and pips	FA	0.61	18	0.4	0.1	4.1	4.1				1	16	0.2		2	0	0	16	27
16-124	Pomfret, black, raw	JA	0.7	99	18.8	2.6	0	0		0.7		110	32	1.9		0	0			0
16-125	Pomfret, white, raw	JA	0.68	92	18.3	2.1	0	0		0.6		94	72	0.9		0	0	2		0
17-691	Popcorn, candied	SN	1	469	6.9	23.8	60.7	15	9.5			0			0		0	0		0
17-692	Popcorn, salted, retail	SN	1	470	9	23.5	59.3	0.6	9.3			730					0	0		0
13-849	Poppy seeds	G	1		20.6	47.1				6.8	0.45	21	1580	11.1		0	0	0	0	0
19-665	Pork chops in mustard and cream, homemade	MR	1	263	15.5	19.4	1	1	0.2	7.61		200	29	0.57		86	0.6	0.3	3	0
19-666	Pork chops in mustard and cream, homemade, weighed with bone	MR	0.84	230	13.6	17	0.9	0.9	0.1	6.66		175	25	0.5		52	0.6	0.3	3	0
19-467	Pork pie, individual	MR	1	370	9.9	26	25.7	1.5	2.9	10.12	0.34	542	53	2.89	2	0	0	0.2	2	4
17-132	Pork scratchings	SN	1	606	47.9	46	0.2	0.2		16.58	0.26	1320	32	2.4		0	0			0
18-555	Pork, belly joint, roasted, lean and fat	MAG	1	293	25.1	21.4	0	0	0	7.43	0.45	90	9	0.7		0	1	0.5	3	0
18-556	Pork, belly joint/slices, grilled, lean and fat	MAG	1	320	27.4	23.4	0	0	0	8.23	0.44	97	20	0.9		0	1.1	0.5	8	0
18-557	Pork, belly joint/slices, raw, lean and fat	MAG	1	258	19.1	20.2	0	0	0	7.25	0.35	69	6	0.6		0	0.8	0.5	8	0
18-558	Pork, belly joint/slices, raw, lean and fat, weighed with bone	MAG	0.92	238	17.6	18.6	0	0	0	6.67	0.32	75	6	0.6		0	0.7	0.5	7	0
18-216	Pork, crackling, cooked	MAG	1	550	36.2	45	0	0		15.3						0				0
18-527	Pork, diced, casseroled, lean	MAG	1	195	36.8	5.3	0	0	0	1.75	0.05	89	8	1.02	0	0	1	0.6	8	0
18-528	Pork, diced, casseroled, lean and fat	MAG	1	203	36.3	6.4	0	0	0	2.14	0.06	88	8	1	0	0	1	0.6	8	0
18-540	Pork, diced, kebabs, grilled, lean	MAG	1	200	37.9	5.4	0	0	0	1.8	0.05	92	8	1.05	0	0	1	0.7	8	0
18-541	Pork, diced, kebabs, grilled, lean and fat	MAG	1	208	37.4	6.5	0	0	0	2.19	0.06	91	8	1.03	0	0	1	0.7	8	0
18-529	Pork, diced, raw, lean	MAG	1	122	23.1	3.3	0	0	0	1.1	0.03	56	5	0.64	0	0	0.6	0.5	5	0
18-530	Pork, diced, raw, lean and fat	MAG	1	132	22.8	4.5	0	0	0	1.54	0.04	55	5	0.63	0	0	0.6	0.5	5	0
18-559	Pork, fat, average, cooked	MAG	1	515	14.2	50.9	0	0	0	17.9		69	10	0.6		0	2.1	0	2	0
18-600	Pork, fat, average, raw	MAG	1	548	10.1	56.4	0	0	0	20.4		47	9	0.4		0	1.3	0.5	2	0
18-531	Pork, fillet medallions, grilled lean	MAG	1	152	36.3	0.8	0	0	0	0.25	0.02	67	10	1.57	0	0	0.2	0.8	6	0
18-532	Pork, fillet medallions, grilled, lean and fat	MAG	1	161	35.9	1.9	0	0	0	0.67	0.03	66	10	1.54	0	0	0.3	0.8	6	0
18-510	Pork, fillet medallions, raw, lean	MAG	1	96	22.8	0.5	0	0	0	0.16	0.01	42	6	0.99	0	0	0.1	0.5	4	0
18-511	Pork, fillet medallions, raw, lean and fat	MAG	1	106	22.6	1.8	0	0	0	0.65	0.02	42	6	0.97	0	0	0.1	0.5	4	0
18-533	Pork, fillet strips, stir-fried in rapeseed oil, lean	MAG	1	168	35.8	2.7	0	0	0	0.38	0.2	66	9	1.56	0	0	0.8	0.6	6	0
18-601	Pork, hand, shoulder joint, raw, lean	MAG	1	121	20.8	4.2	0	0		1.36	0.11	73	6	0.9		0	0.5	0.5	3	0
18-602	Pork, hand, shoulder joint, raw, lean and fat	MAG	1	218	18.1	16.2	0	0		5.3		67	7	0.8		0	0.8	0.5	3	0
18-603	Pork, hand, shoulder joint, roasted, lean	MAG	1	202	30.8	8.8	0	0		3.02	0.15	78	7	1.3		0	0.7	0.5	1	0
18-604	Pork, hand, shoulder joint, roasted, lean and fat	MAG	1	259	27.5	16.5	0	0		5.7		77	7	1.2		0	1	0.5	1	0
18-608	Pork, lean, average, raw	MAG	1	116	22.2	3.1	0	0	0	1.04	0.05	57	6	0.75		0	0.4	0.5	6	0
18-512	Pork, leg joint, raw, lean	MAG	1	122	23.1	3.3	0	0	0	1.1	0.03	56	5	0.64	0	0	0.6	0.5	5	0
18-514	Pork, leg joint, raw, lean and fat	MAG	1	215	19.9	15	0	0	0	5.32	0.16	51	4	0.56	0	0	0.9	0.5	5	0
18-513	Pork, leg joint, raw, lean and fat, trimmed	MAG	1	142	22.4	5.8	0	0	0	1.99	0.06	55	5	0.62	0	0	0.7	0.5	5	0
18-515	Pork, leg joint, roasted, lean	MAG	1	186	33.3	5.9	0	0	0	2.04	0.05	58	6	0.98	0	0	1	0.4	0	0
18-517	Pork, leg joint, roasted, lean and fat	MAG	1	261	29.6	15.9	0	0	0	5.64	0.16	53	5	0.84	0	0	1.2	0.4	0	0
18-516	Pork, leg joint, roasted, lean and fat, trimmed	MAG	1	203	32.5	8.1	0	0	0	2.85	0.08	57	6	0.95	0	0	1.1	0.4	0	0
18-534	Pork, loin chops, grilled, lean	MAG	1	194	35.1	5.9	0	0	0	2.15	0.06	57	6	0.62	0	0	1.2	0.5	4	0
18-535	Pork, loin chops, grilled, lean and fat	MAG	1	237	33.3	11.5	0	0	0	4.27	0.12	54	6	0.58	0	0	1.3	0.5	4	0
18-536	Pork, loin chops, raw, lean and fat	MAG	1	191	21.3	11.7	0	0	0	4.38	0.13	45	5	0.41	0	0	0.6	0.4	4	0
18-537	Pork, loin chops, raw, lean and fat, weighed with bone	MAG	0.85	162	18.1	10	0	0	0	3.72	0.11	38	4	0.35	0	0	0.5	0.3	3	0
18-613	Pork, loin chops, roasted, lean	MAG	1	196	39.6	4.2	0	0	0	1.46	0.04	84	9	0.75	0	0	0.7	0.4	7	0
18-610	Pork, loin chops, roasted, lean and fat	MAG	1	247	36.2	11.4	0	0	0	4.04	0.12	77	8	0.68	0	0	0.9	0.4	7	0
18-611	Pork, loin chops, roasted, lean and fat, weighed with bone	MAG	0.77	191	27.9	8.8	0	0	0	3.11	0.09	59	6	0.52	0	0	0.7	0.3	5	0
18-518	Pork, loin medallions, raw, lean	MAG	1	116	24.8	1.9	0	0	0	0.65	0.02	41	5	0.43	0	0	0.4	0.3	4	0
18-519	Pork, loin medallions, raw, lean and fat	MAG	1	141	23	5.4	0	0	0	1.96	0.06	40	5	0.42	0	0	0.5	0.3	4	0
18-520	Pork, loin medallions, raw, lean and fat, trimmed	MAG	1	122	23.4	3.1	0	0	0	1.09	0.03	41	5	0.43	0	0	0.4	0.3	4	0
18-538	Pork, loin steaks, fried in rapeseed oil, lean	MAG	1	178	33.9	4.7	0	0	0	1.09	0.21	72	7	0.64	0	0	0.6	0.4	5	0
18-539	Pork, loin steaks, fried in rapeseed oil, lean and fat	MAG	1	235	31.7	12	0	0	0	3.94	0.27	66	6	0.59	0	0	0.9	0.4	5	0
18-524	Pork, loin steaks, grilled, lean	MAG	1	194	35.1	5.9	0	0	0	2.15	0.06	57	6	0.62	0	0	1.2	0.5	4	0
18-526	Pork, loin steaks, grilled, lean and fat	MAG	1	247	32.7	12.9	0	0	0	4.83	0.14	53	6	0.57	0	0	1.4	0.5	4	0
18-525	Pork, loin steaks, grilled, lean and fat, trimmed	MAG	1	210	34.4	8	0	0	0	2.94	0.08	56	6	0.61	0	0	1.3	0.5	4	0
18-521	Pork, loin steaks, raw, lean	MAG	1	110	23.2	1.9	0	0	0	0.66	0.02	49	5	0.44	0	0	0.39	0.3	4	0
18-522	Pork, loin steaks, raw, lean and fat	MAG	1	187	21.4	11.2	0	0	0	4.16	0.12	45	5	0.41	0	0	0.6	0.4	4	0
18-523	Pork, loin steaks, raw, lean and fat, trimmed	MAG	1	140	22.5	5.5	0	0	0	2.04	0.06	47	5	0.43	0	0	0.5	0.3	4	0
18-605	Pork, loin steaks, stewed, lean	MAG	1	157	33.2	2.7	0	0	0	0.94	0.03	70	7	0.63	0	0	0.6	0.3	6	0
18-612	Pork, loin steaks, stewed, lean and fat	MAG	1	212	31.3	9.7	0	0	0	3.61	0.11	64	7	0.58	0	0	0.9	0.3	6	0
18-606	Pork, mince, raw	MAG	1	164	19.2	9.7	0	0		3.57	0.19	66	7	0.9		0	0.8	0.5	2	0
18-607	Pork, mince, stewed	MAG	1	191	24.4	10.4	0	0		3.9	0.17	61	13	1.4		0	0.9	0.5	2	0
18-542	Pork, shoulder chops (collar), braised, lean	MAG	1	213	30.5	10.1	0	0		3.57	0.18	59	32	1.5		0	0.4	1	1	0
18-543	Pork, shoulder chops (collar), braised, lean and fat	MAG	1	247	28.1	15	0	0		5.5		59	29	1.4		0	0.6	0.5	1	0
18-544	Pork, shoulder chops (collar), braised, lean and fat, weighed with bone	MAG	0.77	190	21.6	11.5	0	0		4.2		44	22	1		0	0.4	0.4	1	0
18-545	Pork, shoulder chops (collar), raw, lean and fat	MAG	1	186	18.5	12.4	0	0		4.5		62	8	0.8		0	0.6	0.5	10	0
18-546	Pork, shoulder chops (collar), raw, lean and fat, weighed with bone	MAG	0.79	147	14.6	9.8	0	0		3.5		49	6	0.6		0	0.5	0.4	8	0
18-547	Pork, shoulder joint (collar), pot-roasted, lean	MAG	1	201	30	9	0	0		3.2		65	8	1.3		0	0.7	0.5	4	0
18-548	Pork, shoulder joint (collar), pot-roasted, lean and fat	MAG	1	260	24.4	18	0	0		6.7		64	9	1		0	1.1	0.5	3	0
18-549	Pork, shoulder joint (collar), raw, lean and fat	MAG	1	218	17.6	16.4	0	0		6		61	8	0.8		0	0.8	0.5	9	0
18-550	Pork, shoulder joint (collar), raw, lean and fat, weighed with bone	MAG	0.74	161	13.1	12.1	0	0		4.4		45	6	0.6		0	0.6	0.4	7	0
18-551	Pork, shoulder steaks (collar), grilled, lean and fat	MAG	1	292	29.2	19.5	0	0		7.49	0.24	140	30	1.4		0	1.2	0.5	4	0
18-552	Pork, shoulder steaks (collar), grilled, lean and fat, weighed with bone	MAG	0.46	132	13.1	8.8	0	0		3.4		63	14	0.6		0	0.5	0.2	2	0
18-554	Pork, shoulder steaks (collar), raw, lean and fat	MAG	1	168	18.7	10.4	0	0		3.7		62	8	0.8		0	0.6	0.5	11	0
18-553	Pork, shoulder steaks (collar), raw, lean and fat, weighed with bone	MAG	0.48	94	9	6.4	0	0		2.5		46	7	0.4		0	0.4	0.2	1	0
19-670	Pork, spare ribs, 'barbecue style', homemade	MR	1	302	20.8	22.3	4.9	5	0.8	6.11		766	37	1.67		0	0.8	0.4	4	1
19-671	Pork, spare ribs, 'barbecue style', homemade, weighed with bone	MR	0.48	142	9.7	10.4	2.3	2.3	0.4	2.82		356	17	0.79		0	0.4	0.2	2	0
19-264	Pork, spare ribs, 'barbecue style', meat only, retail, reheated	MR	1	281	26.3	17.1	5.8	4.4	0.6	6.2	0.31	440	70	1.6		44	1.7	0.4	7	0
19-265	Pork, spare ribs, 'barbecue style', meat only, retail, reheated, weighed with bone	MR	0.35	98	9.2	6	2	1.5		2.2		150	25	0.6		13	0.6	0	3	0
18-499	Pork, spare ribs, Chinese barbecue, takeaway	MAG	1		22.1	18.7						485	48	1.92		11				0
19-672	Pork, spare ribs, in black bean sauce, meat and sauce only, homemade	MR	1	216	14.3	14.5	5.8	5.1				774	24	1.51			0.6	0.3	2	0
19-673	Pork, spare ribs, in black bean sauce, meat and sauce only, homemade, weighed with bone	MR	0.48	123	8.2	8.2	3.3	2.9				441	14	0.87		0	0.3	0.1	1	0
18-609	Pork, spare ribs, raw, lean and fat	MAG	1	195	18.7	13.4	0	0	0	5.27	0.2	98	15	0.8		0	0.8	0.5	2	0
19-667	Pork, stir-fried with vegetables, homemade	MR	1	103	16.4	2.9	2.6	1.2		0.58		336	12	1.2	0	15	0.1	0.6	9	14
19-668	Pork, sweet and sour, made with lean pork, homemade	MR	1	162	14.5	6.3	11	7.2		1.02		63	13	0.67	3	27	0.5	0.3	11	15
19-669	Pork, sweet and sour, made with sweet and sour cook in sauce	MR	1	148	15.3	4.9	11.4	10	0.4	1.11		165	9	0.53	1	50	0.4	0.3	3	1
18-429	Pork, trotters and tails, boiled with added salt	MG	0.54	280	19.8	22.3	0	0				1620	130	0.7		0	0	1	3	0
11-788	Porridge oats, unfortified	A	1	381	10.9	8.1	70.7	0.3	7.8	1.28	0.09	1	50	3.64	0	0	0	0	32	0
11-789	Porridge oats, unfortified, cooked, made up with semi-skimmed milk	A	1	84	4.6	2.3	12.1	4.1	1	1.03	0.02	39	117	0.59	23	18	0	0.3	10	1
11-1106	Porridge, made with milk and water	AI	1	72	3.1	1.9	11.2	2.5	1	0.71		22	69	0.46	16	10	0	0.4	6	1
11-1107	Porridge, made with water	AI	1	47	1.4	1	8.8	0	1	0.16		0	6	0.45	0	0	0	0	2	0
11-1108	Porridge, made with whole milk	AI	1	112	4.9	4.7	13.3	4.8	0.9	2.54		44	131	0.46	32	40	0	0.9	8	1
17-234	Port	QF	1	157	0.1	0	12	12	0	0		4	4	0.4		0	0	0	0	0
17-849	Pot savouries	SN	1	365	11.6	10.9	58.8	8.2				600	180	4.1			0	0		0
17-682	Pot savouries, made up	SN	1	103	3.3	3.1	16.7	2.3				170	51	1.2			0	0		0
15-849	Potato cakes, fried in rapeseed oil	DR	1	210	3.9	8.4	31.4	1.1	2.1	1.79		21	40	0.73	9	26	0	0.1	15	6
13-024	Potato chips, crinkle cut, frozen, fried in corn oil	DAP	1	290	3.6	16.7	33.4	0.9		3.1		78	16	0.9	6	0	0	0	27	13
13-486	Potato chips, fine cut, from fast food outlets	DAP	1	290	3.5	14.2	39.7	0.3	3.8	2.5	0.42	193	18	0.72	2	0	0	0	38	2
50-684	Potato chips, fine cut, frozen, fried in blended vegetable oil	DAP	1	364	4.5	21.3	41.2	0.6		1.8		97	19	1	8	0	0	0	34	12
13-026	Potato chips, fine cut, frozen, fried in corn oil	DAP	1	364	4.5	21.3	41.2	0.6		4		97	19	1	8	0	0	0	34	12
50-686	Potato chips, fine cut, frozen, fried in dripping	DAP	1	364	4.5	21.3	41.2	0.6		11.8		98	19	1	9		0	0	34	12
13-613	Potato chips, fried in beef dripping, from takeaway fish and chip shops	DAR	1	214	3.5	8.4	33.2	0.6	3.2	4.2		16	16	0.72	2		0	0	46	2
13-485	Potato chips, fried in commercial oil, from takeaway fish and chip shops	DAP	1	214	3.5	8.4	33.2	0.6	3.2	4.29	0.02	16	16	0.72	2	0	0	0	46	2
13-612	Potato chips, fried in palm oil, from takeaway fish and chip shops	DAR	1	214	3.5	8.4	33.2	0.6	3.2	3.97		16	16	0.72	2	0	0	0	46	2
13-614	Potato chips, fried in rapeseed oil, from takeaway fish and chip shops	DAR	1	214	3.5	8.4	33.2	0.6	3.2	0.55		16	16	0.72	2	0	0	0	46	2
13-595	Potato chips, homemade, fried in corn oil	DAP	1	197	3.2	6.7	33.1	1.5	3.4	0.98		3	12	0.33	2	0	0	0	10	9
13-596	Potato chips, homemade, fried in dripping	DAP	1	197	3.2	6.7	33.1	1.5	3.4	3.37		4	13	0.54	2		0	0	10	9
13-555	Potato chips, homemade, fried in rapeseed oil	DAP	1	202	3.6	6.7	34.1	0.9	3.4	0.44		3	15	0.64	2	0	0	0	16	11
13-597	Potato chips, homemade, fried in sunflower oil	DAP	1	197	3.2	6.7	33.1	1.5	3.4	0.82		3	12	0.33	2	0	0	0	10	9
13-557	Potato chips, microwave, cooked	DAP	1	221	3.6	9.6	32.1	0.6	2.9	0.55		40	17	1	1	0	0	0	20	11
13-487	Potato chips, oven ready, no batter, baked	DAP	1	189	3.2	4.9	35.3	1	3.5	0.78	0.02	31	14	0.72	2	0	0	0	22	1
13-488	Potato chips, oven ready, with batter, baked	DAP	1	202	3.4	6.1	35.6	0.4	3.3	1.3	0.02	193	17	0.7	1	0	0	0	13	1
50-681	Potato chips, straight cut, frozen, fried in blended oil	DAP	1	273	4.1	13.5	36	0.7		1.2		29	15	0.9	7	0	0	0	30	16
13-025	Potato chips, straight cut, frozen, fried in corn oil	DAP	1	273	4.1	13.5	36	0.7		2.5		29	15	0.9	7	0	0	0	30	16
50-683	Potato chips, straight cut, frozen, fried in dripping	DAP	1	273	4.1	13.5	36	0.7		7.5		30	15	0.9	8		0	0	30	16
13-027	Potato chips, thick cut, frozen, fried in corn oil	DAP	1	234	3.6	10.2	34	0.8		1.9		41	13	0.8	7	0	0	0	30	12
17-671	Potato crisps, fried in sunflower oil	SNA	1	493	6.2	28.8	55.8	0.9	4.4	2.48	0.07	604	48	1.46	2	5	0	0	62	17
17-693	Potato crisps, low fat	SN	1	458	6.6	21.5	63.5	1.5		1.85	0.05	730	36	1.8		0	0	0	48	14
13-038	Potato croquettes, fried in blended oil	DAR	1	214	3.7	13.1	21.6	0.5		1.7		420	44	0.9			0	0	2	2
13-615	Potato powder, instant, made up with semi-skimmed milk	DAR	1	67	2.4	0.5	14.2	1.5		0.3		100	45	0.4		7	0	0.1	4	23
13-616	Potato powder, instant, made up with skimmed milk	DAR	1	66	2.4	0.1	14.2	1.5		0		100	45	0.4		1	0	0.1	4	23
13-558	Potato powder, instant, made up with water	DAR	1	57	1.5	0.1	13.5	0.7	1.2	0		100	13	0.4		1	0	0	2	23
13-617	Potato powder, instant, made up with whole milk	DAR	1	76	2.4	1.2	14.8	2				100	44	0.4		15	0	0.1	4	23
13-598	Potato powder, instant, raw	DAR	1	320	8.4	0.6	74.9	4.1	7.7	0.1		450	73	2.2		0	0	0	13	130
13-533	Potato products, shaped, frozen, baked	DA	1	190	2.5	8.3	28.1	0.4	2.7	0.89	0.18	254	29	0.74		0	0	0	17	44
17-643	Potato rings	SN	1	480	3.6	22.4	70.5	0.3	2.6	1.92	0.26	845	26	0.8	2	5	0	0	5	3
17-642	Potato snacks, pringle-type, fried in vegetable oil	SNA	1	519	4.3	31.8	57.4	1.5	2.9	8.41	0.05	599	35	1.1	2	5	0	0	62	
13-483	Potato wedges, retail, cooked	DAR	1	176	2.8	5.5	30.6	0.8	4.3	2.49	0.02	198	21	2.54	1	2	0	0	10	0
15-259	Potato, leek and celery bake	DR	1	122	4.4	6.5	12.6	1.6		3.9		490	100	0.6	9	80	0.1	0.1	11	3
15-261	Potatoes with onions and eggs, fried	DR	1	316	7.8	23.8	19.1	1.4		4.3		540	40	1.4	28	85	0.8	1.1	18	4
15-850	Potatoes, duchesse	DR	1	124	3.1	5.1	17.5	0.8	1.6	2.89		53	12	0.51	8	65	0.4	0.3	20	9
13-610	Potatoes, new and salad, boiled in salted water, flesh and skin	DAE	1	68	1.8	0.1	14.9	1.1	1.8	0.04		26	11	0.61	0	0	0	0	21	7
13-495	Potatoes, new and salad, boiled in unsalted water, flesh and skin	DAE	1	68	1.8	0.1	14.9	1.1	1.8	0.04		3	11	0.61	0	0	0	0	21	7
13-618	Potatoes, new and salad, flesh only, raw	DAE	1	68	1.7	0.1	16.1	1.3	1.8	0.04		3	6	0.11	0	0	0	0	25	7
13-619	Potatoes, new, frozen, `roast' in corn oil	DAE	1	157	2.5	6.6	23.4	1	3	0.8		100	13	0.6	0	0	0	0	25	5
13-491	Potatoes, old, baked, flesh and skin	DAM	1	97	2.5	0.2	22.6	1.4	2.6	0.1		2	11	0.63	1	0	0	0	18	6
13-620	Potatoes, old, baked, flesh only	DAM	1	77	2.2	0.1	18	0.7		0		1	7	0.4	1	0	0	0	10	3
13-621	Potatoes, old, baked, flesh only, weighed with skin	DAM	0.67	52	1.5	0.1	12.1	0.5		0		1	5	0.3	1	0	0	0	7	2
13-605	Potatoes, old, boiled in salted water, flesh only	DAM	1	74	1.8	0.1	17.5	0.8	1.6	0.03		64	6	0.34	1	0	0	0	18	9
13-490	Potatoes, old, boiled in unsalted water, flesh only	DAM	1	74	1.8	0.1	17.5	0.8	1.6	0.03		1	6	0.34	1	0	0	0	18	9
13-553	Potatoes, old, mashed with butter	DAM	1	102	1.9	3.9	15.9	1	1.4	2.42		36	14	0.3	4	49	0	0.1	17	8
13-554	Potatoes, old, mashed with reduced fat spread	DAM	1	93	1.8	2.8	15.9	1	1.4	0.68		30	13	0.31	3	31	0.3	0.1	17	8
13-494	Potatoes, old, microwaved, flesh and skin	DAM	1	92	2.6	0.1	21.5	2.1	2.7	0.03		2	13	0.75	1	0	0	0	33	5
13-566	Potatoes, old, potato wedges, with skin, cooked in sunflower oil, homemade	DAM	1	145	2.9	3.8	26.5	1.7	3	0.47		2	13	0.74	1	0	0	0	21	7
13-489	Potatoes, old, raw, flesh only	DAM	0.85	82	1.9	0.1	19.6	0.9	2	0.03	0	2	7	0.32	1	0	0	0	13	14
13-599	Potatoes, old, roasted in corn oil	DAM	1	161	2.6	5.7	26.4	1.2	2.7	0.84		3	9	0.43	1	0	0	0	8	13
13-600	Potatoes, old, roasted in lard	DAM	1	161	2.6	5.7	26.4	1.2	2.7	2.29		3	10	0.44	1	0		0	8	13
13-534	Potatoes, old, roasted in rapeseed oil	DA	1	161	2.6	5.7	26.4	1.2	2.7	0.4		3	9	0.43	1	0	0	0	8	13
13-492	Potatoes, old, roasted in sunflower oil, flesh only	DAM	1	161	2.6	5.7	26.4	1.2	2.7	0.7		3	9	0.44	1	0	0	0	8	13
13-493	Potatoes, old, wedges, with skin, homemade, cooked in rapeseed oil	DAM	1	145	2.9	3.8	26.5	1.7	3	0.27		2	13	0.74	1	0	0	0	21	7
18-305	Poussin, raw, meat and skin	MCA	1	202	19.1	13.9	0	0		3.8		70	7	0.6	8	24	0.6	0	9	0
18-306	Poussin, raw, meat and skin, weighed with bone	MCA	0.58	117	11.1	8.1	0	0		2.2		40	4	0.3	5	14	0.3	0	5	0
11-1023	Prawn crackers, takeaway	AT	1	570	0.3	39	58.2	2.2	0.9	3.64	3.14	767	21	1.55		0	0	0	2	0
16-388	Prawns, king, grilled from raw	JK	1	102	23.5	0.9	0	0	0	0.2	0.14	305	59	0.43	7	0	0	1.6	10	0
16-389	Prawns, king, purchased cooked	JK	1	68	16.2	0.4	0	0	0	0.1	0.07	643	49	0.27	12	0	0	1.4	10	0
16-481	Prawns, king, purchased cooked, weighed with shells	JK	0.54	37	8.7	0.2	0	0	0	0.05	0.04	347	26	0.15	6	0	0	0.8	5	0
16-387	Prawns, king, raw	JK	0.54	77	17.6	0.7	0	0	0	0.17	0.12	215	44	0.7	5	0	0	1.3	11	0
16-482	Prawns, standard, dried	JK	1	377	83.1	4.9	0	0	0	0.81	1.1	3172	350	5.4	71	0	0	12.7	54	0
16-384	Prawns, standard, purchased cooked	JK	0.35	70	15.4	0.9	0	0	0	0.15	0.2	588	65	1	13	0	0	2.3	10	0
17-758	Pre-mixed spirit based drinks	Q	1	52	0	0	8	8	0	0						0	0	0		
14-230	Prickly pears, flesh and seeds	FA	0.61	49	0.7	0.3	11.5	11.5		0.1		4	53	0.4		7	0	0		22
12-405	Profiteroles with sauce, frozen	BR	1	346	5.5	25.7	24.6	17	1.4	14.01		130	58	1.52	12	129	0.3	0.3	9	0
14-289	Prune juice	FC	1	57	0.5	0.1	14.4	14.4		0		12	14	0.7	3		0	0	0	0
14-237	Prunes, canned in juice, whole contents	FA	0.93	79	0.7	0.2	19.7	19.7		0		18	26	2.2		23	0	0	5	0
14-231	Prunes, flesh and skin	FA	1	160	2.8	0.5	38.4	38.4				12	38	2.9		26	0	0	4	0
14-233	Prunes, flesh and skin, stewed with sugar	FA	1	103	1.3	0.2	25.5	25.5		0		5	18	1.4		12	0	0	0	0
14-234	Prunes, flesh and skin, stewed with sugar, weighed with stones	FA	0.92	95	1.2	0.2	23.5	23.5		0		5	17	1.3		11	0	0	0	0
14-235	Prunes, flesh and skin, stewed without sugar	FA	1	81	1.4	0.3	19.5	19.5		0.1		6	19	1.5		13	0	0	0	0
14-236	Prunes, flesh and skin, stewed without sugar, weighed with stones	FA	0.91	74	1.3	0.2	17.8	17.8		0		5	17	1.3		12	0	0	0	0
14-232	Prunes, flesh and skin, weighed with stones	FA	0.84	134	2.4	0.4	32.3	32.3				10	32	2.4		22	0	0	3	0
14-391	Prunes, ready-to-eat, semi-dried	FA	1	149	2.3	0.3	36.5	36.5	5.2	0.06	0.02	3	64	1.44	2	39	0	0	1	0
14-398	Prunes, ready-to-eat, semi-dried, weighed with stones	FA	0.86	128	2	0.3	31.4	31.4	4.5	0.05	0.02	3	55	1.24	2	33	0	0	1	0
11-1037	Pudding, bread and butter, homemade	AS	1	137	6.3	5.3	17	12.4	0.3	2.11		130	141	0.57				1.3	10	2
11-1051	Pudding, Christmas, homemade	AS	1	316	5	9.8	54.6	33.8				119	69	1.74		19		0.3	14	0
11-1022	Pudding, Christmas, retail	AS	1	285	3	6.9	56.3	46.2	4	3.57		100	35	1.2				0	9	0
11-1065	Pudding, Eve's pudding, homemade	AS	1	252	3.3	13.4	31.4	20	1.4	7.88		216	56	0.57	15	170	0.6	0.5	5	6
11-1097	Pudding, Queen of Puddings, homemade	AS	1	195	5	7.6	34.2	27.5		4.08		149	84	0.69	15	88	0.6	0.9	8	3
12-580	Pudding, rice, canned	BR	1	85	3.3	1.3	16.1	8.7		0.76	0.01	43	88	0.1	28	19	0	0	0	0
12-553	Pudding, rice, canned, low fat	BR	1	81	3.5	0.8	16	8.7	0.1	0.5		43	88	0.1	28	19	0	0	0	0
12-514	Pudding, rice, homemade, with semi-skimmed milk	BR	1	127	4.2	4.4	19	10.3	0.1	2.79		67	128	0.05	33	53	0	0.9	5	2
12-607	Pudding, rice, homemade, with skimmed milk	BR	1	114	4.3	2.9	19.1	10.4	0.1	1.8		65	133	0.06	33	33	0	0.9	5	1
12-608	Pudding, rice, homemade, with whole milk	BR	1	145	4.2	6.5	18.9	10.2	0.1	4.07		63	128	0.06	34	72	0	0.9	5	2
11-1021	Pudding, sponge, canned	AS	1	265	3.1	9.1	45.4	25.8		4.98	0.04	340	50	1.2	4			0	3	0
11-1119	Pudding, sponge, homemade	AS	1	327	5.7	14.6	46.2	18.5	1.4	4.82		299	69	0.99				0.6	9	0
11-1120	Pudding, sponge, with dried fruit, homemade	AS	1	332	5.5	13.4	50.5	25.2		4.24		277	72	1.2				0.5	9	0
11-1121	Pudding, sponge, with jam or treacle, homemade	AS	1	333	5.3	13.3	51.1	25.8	1.2	4.41		291	65	0.94				0.5	8	1
11-1122	Pudding, spotted dick, homemade	AS	1	344	4.5	16.1	48.3	19.1		9.02		226	92	0.84		17	0	0.2	6	1
11-1124	Pudding, suet, homemade	AS	1	352	4.8	17.6	46.4	14.5		9.88		246	92	0.79		18	0	0.3	5	1
14-842	Pumpkin seeds	GA	1	565	24.4	45.6	15.2	1.1		7	0.13	18	39	10		38	0	0		0
13-549	Pumpkin, flesh only, boiled in unsalted water	DG	1	12	0.6	0.3	1.9	1.8		0.1		0	23	0.1		160	0	0	10	7
13-326	Pumpkin, flesh only, raw	DG	0.67	13	0.7	0.2	2.2	1.7		0.1		0	29	0.4		75	0	0	10	14
11-911	Puri, homemade	AF	1	366	7.2	22.3	36.5	1.2	3.5	2.66		279	109	2.47	0		0	0	32	0
12-948	Quiche, cheese and egg, homemade	CD	1	305	12.5	22.3	14.6	1.6	1.2	10.4		310	259	0.85	28	136	0.9	1.5	12	1
11-995	Quiche, cheese and egg, wholemeal, homemade	CD	1	294	13	20.4	15.6	1.6	2.1	11.82		310	240	1.03	32	244	1	1.5	17	0
12-952	Quiche, Lorraine, homemade	CD	1	358	15.3	26	16.8	2.2	1.3	11.19		588	228	0.9	28	105	0.8	1.5	12	1
12-936	Quiche, Lorraine, shortcrust pastry, retail	CD	1	269	9.1	17.6	19.7	3.2	1.3	8.31	0.3	339	147	0.61	16	109		0.5	9	0
12-953	Quiche, Lorraine, wholemeal pastry, homemade	CD	1	354	15.8	24.9	18	2.2	2.3	13.37		587	206	1.1	33	232	0.9	1.5	15	1
12-954	Quiche, mushroom, homemade	CD	1	278	9.9	20	15.5	1.3	1.4	8.97		253	198	0.78	21	98	0.6	1.1	13	1
12-955	Quiche, mushroom, wholemeal, homemade	CD	1	267	10.5	18.1	16.6	1.3	2.4	10.55		252	177	0.97	25	217	0.7	1.1	18	1
12-949	Quiche, vegetable, retail	CD	1	289	8.1	19.7	21.2	3.5	2.8	8.34	0.56	200	170	0.94	18	155	0	0.2	15	0
14-241	Quinces, flesh only	FA	0.69	26	0.3	0.1	6.3	6.3		0		3	14	0.3		0	0	0		15
14-843	Quinoa, raw	GA	1	309	13.8	5	55.7	6.1	7	0.5		61	79	7.8			0	0		0
15-262	Quorn korma	DR	1	140	3.7	7	16.7	1.3		3.7		180	17	0.4		16	0	0	4	1
13-574	Quorn, pieces, as purchased	DG	1	73	14	1.4	1.1	0.4	8.3	0.4		300		0.6		0	0	0.3	21	0
18-387	Rabbit, raw, meat only	MEC	1	137	21.9	5.5	0	0	0	2.1		67	22	1				10	5	0
18-388	Rabbit, stewed, meat only	MEC	1	114	21.2	3.2	0	0	0	1.7		48	39	1.1				3	5	0
18-389	Rabbit, stewed, meat only, weighed with bone	MEC	0.6	68	12.7	1.9	0	0		1		29	23	0.7				2	3	0
13-329	Raddiccio, raw	DG		14	1.4	0.2	1.7	1.7				7	22	0.3		0	0	0	15	5
13-332	Radish leaves, raw	DG	0.9	33	3.5	0.5	3.5					110	200	3.8		612	0	0		63
13-656	Radish, red, flesh and skin, raw	DG	0.96	12	0.7	0.4	1.4	1.4	1.1	0.2		21	24	0.19	1	0	0	0	38	17
13-331	Radish, white/mooli, raw	DG	0.87	15	0.8	0.1	2.9	2.9		0		27	30	0.4		0	0	0	38	24
14-393	Raisins, dried	FA	1	256	3	1	62.6	62.6	2.7	0.15	0.02	17	58	2.21	3	2	0	0	6	0
17-832	Raita, homemade	WC	1	57	4.4	2.4	5.8	5.8	0.4	1.32		69	151	0.71	45	36	0	0.1	18	2
12-595	Raita, yogurt and gram flour, homemade	BV	1	103	3.3	6.6	8.1	5.3	1.4	3.83		28	84	0.48	15	92	0.1	0.1	15	2
14-243	Rambutan, flesh only	FA	0.4	69	1	0.4	16.3	16.3				1	14	0.1		0	0	0		78
13-333	Rape leaves, raw	DG	0.87	37	3.8	0.3	4.8						250	1.7		323	0	0		55
14-375	Raspberries, raw	FA	1	25	0.8	0.3	5.1	5.1	3.7	0.1		0	16	0.41	4	1	0	0	55	19
14-245	Raspberries, stewed with sugar	FA	1	63	1.2	0.3	15	15		0.1		2	22	0.6		1	0	0	5	21
14-246	Raspberries, stewed without sugar	FA	1	24	1.4	0.3	4.4	4.4		0.1		2	24	0.7		1	0	0	6	23
15-659	Ratatouille, homemade	DR	1	82	1.2	7	3.8	3.3		0.88		3	18	0.49		50	0	0	16	15
15-854	Re-fried beans	DR	1	169	7.1	8.6	15	1.4		2.54		87	35	2.13				0	35	1
15-853	Red pea loaf	DR	1	127	9.2	3.4	15.6	0.9		0.78		28	51	2.46		19	0.3	0.3	41	1
11-877	Red rice, boiled in unsalted water	AC	1	129	3	1.2	28.2	0.2	1.4	0.18	0.01	7	24	0.39	0	0	0	0	10	0
16-127	Red snapper, flesh only, fried in blended oil, weighed with bones and skin	JA	1	126	24.5	3.1	0	0		0.6		120	53	0.4	65	4	3	2		0
16-128	Red snapper, flesh only, fried in blended oil, weighed with bones and skin	JA	0.51	64	12.5	1.6	0	0		0.3		59	27	0.2	33	2	1.5	1		0
16-129	Red snapper, flesh only, fried in sunflower oil	JA	1	126	24.5	3.1	0	0		0.7		120	53	0.4	65	4	3	2		0
16-130	Red snapper, flesh only, fried in sunflower oil, weighed with bones and skin	JA	0.51	64	12.5	1.6	0	0		0.3		59	27	0.2	33	2	1.5	1		0
16-126	Red snapper, flesh only, raw	JA	0.47	90	19.6	1.3	0	0		0.3		77	40	0.3	49	3	2.3	1		0
14-249	Redcurrants, raw	FA	0.97	21	1.1	0	4.4	4.4				2	36	1.2		4	0	0		40
14-250	Redcurrants, stewed with sugar	FA	1	53	0.9	0	13.3	13.3		0		1	28	0.9		3	0	0		23
14-251	Redcurrants, stewed without sugar	FA	1	17	0.9	0	3.8	3.8		0		1	30	1		3	0	0		26
16-131	Redfish, raw	JA	0.45	98	18.4	2.7	0	0		0.5		73	15	0.6		8		2		0
17-708	Relish, corn/cucumber/onion	WCN	1	144	1	0.3	36.6	28.9	1.5	0		420	13	0.3			0	0		
17-354	Relish, tomato based	WCN	1	114	1.2	0.1	27.6	25.1		0		480	13	0.3			0	0		
14-252	Rhubarb, stems only, raw	FA	0.87	7	0.9	0.1	0.8	0.8		0		3	93	0.3		10	0	0	7	6
14-253	Rhubarb, stems only, stewed with sugar	FA	1	48	0.9	0.1	11.5	11.5		0		1	33	0.1		5	0	0	4	5
14-389	Rhubarb, stems only, stewed without sugar	FA	1	14	1	0.6	1.2	1.2	1.3	0.06		1	76	0.2	1	5	0	0	4	5
15-855	Rice and black-eye beans	DR	1	170	5.6	2.2	34.1	0.9		0.95		15	19	1.3				0	50	0
15-856	Rice and black-eye beans, brown rice	DR	1	164	5.9	2.4	31.6	1		0.96		15	18	1.53				0	54	0
15-857	Rice and pigeon peas	DR	1	163	4.9	2.2	33.1	0.7		0.89		18	27	0.64				0	12	0
15-858	Rice and pigeon peas, brown rice	DR	1	157	5.2	2.3	30.8	0.8		0.9		17	25	0.87				0		0
15-859	Rice and red kidney beans	DR	1	158	5.2	2.1	31.5	0.5		0.88		15	20	1.08	5			0	14	0
15-860	Rice and red kidney beans, brown rice	DR	1	152	5.5	2.3	29.1	0.6		0.89		15	19	1.31				0	18	0
15-861	Rice and split peas	DR	1	186	5.8	2.5	37.3	0.8		1		20	13	1.04				0		0
15-862	Rice and split peas, brown rice	DR	1	179	6.2	2.7	34.7	0.9		1.01		20	11	1.3				0		0
11-867	Rice, brown, basmati, boiled in unsalted water	AC	1	131	3.3	1.1	28.7	0.3	1.2	0.21	0.01	0	3	1.12	0	0	0	0	5	0
11-866	Rice, brown, basmati, raw	AC	1	355	8.9	3.1	77.6	0.8	3.3	0.58	0.02	1	9	3.03	0	0	0	0	29	0
11-871	Rice, brown, easy cook, boiled in unsalted water	AC	1	157	3.2	1.3	35.3	0.3	1.5			1	4	0.44	1	0	0	0	3	0
11-870	Rice, brown, easy cook, raw	AC	1	366	7.5	3.1	82.1	0.7	3.5			2	10	1.02	2	0	0	0	16	0
11-869	Rice, brown, wholegrain, boiled in unsalted water	AC	1	132	3.6	0.9	29.2	0.1	1.5	0.17	0.01	4	17	0.53	0	0	0	0	7	0
11-868	Rice, brown, wholegrain, raw	AC	1	333	7.7	1.5	77	0.7	3	0.28	0.01	0	11	1.05	0	0	0	0	22	0
11-885	Rice, egg fried, ready cooked, re-heated, retail, not takeaway	AC	1	169	3.9	5.3	28.1	0	2.8	0.72	0.25	409	28	0.41	3	4	0	0	8	0
11-444	Rice, egg fried, takeaway	AC	1	186	4.3	4.9	33.3	0	1.1	0.62	0.31	417	12	0.47		6	0.3	0.4	8	0
11-968	Rice, pilau, plain, homemade	AC	1	134	2.5	3.7	24.3	0.8	0.6	0.47		1	11	0.89	0	1	0	0	2	0
11-876	Rice, red, raw	AC	1	356	7	2.9	80.4	0.9	4.1	0.53	0.03	2	15	2.15	0	0	0	0	23	0
11-881	Rice, savoury, including chicken, beef, mushroom and vegetable varieties, dried, cooked	AC	1	155	3.7	1.4	34	3.2	1.7	0.46	0.02	290	28	0.51	3	26	0	0	22	1
11-880	Rice, savoury, including chicken, beef, mushroom and vegetable varieties, dried, uncooked	AC	1	369	8	2.7	83.3	6.7	3.6	0.91	0.03	1231	40	1.01	3	92	0	0	48	5
11-875	Rice, Thai fragrant, boiled in unsalted water	AC	1	133	2.3	0.4	32.1	0	0	0.09	0	4	13	0.05	0	0	0	0	6	0
11-874	Rice, Thai fragrant, raw	AC	1	352	6.4	1.1	84.5	0.1	0.8	0.27	0.01	1	4	0.17	0	0	0	0	15	0
11-858	Rice, white, basmati, boiled in unsalted water	AC	1	117	2.8	0.7	26.5	0	0.6	0.16	0.01	4	14	0.08	0	0	0	0	5	0
11-860	Rice, white, basmati, easy cook, boiled in unsalted water	AC	1	138	3.5	0.4	32.2	0	0	0.09	0.01	4	18	0.07	0	0	0	0	8	0
11-859	Rice, white, basmati, easy cook, raw	AC	1	350	8.1	0.4	83.8	0.6	1.4	0.11	0	3	23	0.9	0	0	0	0	20	0
11-857	Rice, white, basmati, raw	AC	1	351	8.1	0.5	83.7	0.1	1.1	0.14	0	1	10	1.73	0	0	0	0	12	0
11-878	Rice, white, Italian Arborio risotto, raw	AC	1	354	6.4	1	85.2	0.2	1.4	0.21	0.01	1	5	0.21	0	0	0	0	13	0
11-862	Rice, white, long grain, boiled in unsalted water	AC	1	131	2.8	0.4	31.1	0	0.5	0.09	0	11	9	0.04	0	0	0	0	4	0
11-864	Rice, white, long grain, easy cook, boiled in unsalted water	AC	1	146	3	0.4	34.7	0	0.7	0.08	0	6	20	0.06	0	0	0	0	6	0
11-863	Rice, white, long grain, easy cook, raw	AC	1	347	7	1.1	82.3	0	1.7	0.23	0.01	2	23	0.37	2	0	0	0	18	0
11-861	Rice, white, long grain, raw	AC	1	355	6.7	1	85.1	0.2	1.1	0.25	0.01	1	16	0.26	0	0	0	0	14	0
11-865	Rice, white, pudding, raw	AC	1	352	5.6	0.9	85.6	0.2	1	0.22	0.01	1	6	0.19	0	0		0	14	0
11-873	Rice, wild, boiled in unsalted water	AC	1	145	5.3	0.6	31.7	0.4	2.5	0.12	0.13	4	16	0.54	0	0	0	0	24	0
11-872	Rice, wild, raw	AC	1	343	12.2	1.1	75.8	0.1	4.3	0.25	0.19	4	8	1.27	0	0	0	0	65	0
19-566	Risotto, chicken, homemade	MR	1	173	8.9	3.3	25.3		0.8	1.54		355	22	0.44		32	0	0		1
11-999	Risotto, plain, homemade	AT	1	184	3.3	4.7	35.6	1	0.9	0.67		447	9	0.19	0	0	0	0	3	0
15-864	Risotto, vegetable, brown rice	DR	1	136	4	6.2	17.3	1.8		0.72		74	25	1.06		14	0	0	16	9
15-863	Risotto, white rice, vegetable, homemade	DR	1	139	3.8	6.1	18.5	1.7		0.71		74	24	0.94		14	0	0	27	18
15-281	Rissoles, brown rice, fried in sunflower oil	DR	1	216	5.6	8.8	30.8	1.5		1.3		350	32	1.7		12	0.1	0.2	10	0
15-282	Rissoles, brown rice, fried in vegetable oil	DR	1	216	5.6	8.8	30.8	1.5		1.2		350	32	1.7		12	0.1	0.2	10	0
15-865	Rissoles, chick pea, fried in sunflower oil	DR	1	243	8	16.7	16	0.4		2.06		11	48	1.7		19	0.2	0.2	10	2
15-866	Rissoles, chick pea, fried in vegetable oil	DR	1	243	8	16.7	16	0.4		1.34		11	48	1.7		19	0.2	0.2	10	2
15-279	Rissoles, lentil, fried in sunflower oil	DR	1	211	8.9	10.5	22	2		1.4		230	39	3.6	4	149	0.1	0.1	20	1
15-280	Rissoles, lentil, fried in vegetable oil	DR	1	211	8.9	10.5	22	2		1.3		230	39	3.6	5	149	0.1	0.1	20	1
15-867	Rissoles, vegetable, fried in sunflower oil	DR	1	121	1.5	7.2	13.2	1.6		1.19		23	17	0.35				0	14	8
15-868	Rissoles, vegetable, fried in vegetable oil	DR	1	121	1.5	7.2	13.2	1.6		0.89		23	17	0.35				0	14	8
11-1109	Rock cakes, homemade	AN	1	386	5.3	14.8	61.8	32	1.4	4.9		382	92	1.14				0.3	6	0
16-134	Rock Salmon/Dogfish, in batter, fried in blended oil	JA	1	295	14.7	21.9	10.3	0		2.9		160	44	0.5		94			4	0
16-135	Rock Salmon/Dogfish, in batter, fried in blended oil, weighed with bones	JA	0.93	274	13.7	20.4	9.6	0		2.7		150	41	0.5		87			4	0
16-136	Rock Salmon/Dogfish, in batter, fried in dripping	JA	1	295	14.7	21.9	10.3	0		9.6		160	44	0.5					4	0
16-137	Rock Salmon/Dogfish, in batter, fried in dripping, weighed with bones	JA	0.93	274	13.7	20.4	9.6	0		8.9		150	41	0.5					4	0
16-138	Rock Salmon/Dogfish, in batter, fried in retail blend oil	JA	1	295	14.7	21.9	10.3	0		5.3		160	44	0.5		94			4	0
16-139	Rock Salmon/Dogfish, in batter, fried in retail blend oil, weighed with bones	JA	0.93	274	13.7	20.4	9.6	0		4.9		150	41	0.5		87			4	0
16-140	Rock Salmon/Dogfish, in batter, fried in sunflower oil	JA	1	295	14.7	21.9	10.3	0		3.1		160	44	0.5		94			4	0
16-141	Rock Salmon/Dogfish, in batter, fried in sunflower oil, weighed with bones	JA	0.93	274	13.7	20.4	9.6	0		2.9		150	41	0.5		87			4	0
16-133	Rock Salmon/Dogfish, raw	JA		154	16.6	9.7	0	0		1.4		120	8	0.9		190	9.1	5	3	0
13-522	Rocket, raw	DG	1	18	3.6	0.4	0	0	1.7	0.07		30	216	1.26	5	190	0	0	88	20
16-301	Roe, cod, hard, coated in batter, fried	JR	1	189	12.4	11.8	8.9	0				510	67	1.4					22	0
16-299	Roe, cod, hard, raw	JR	1	104	21.7	1.9	0	0		0.4	0.49	110	11	1		79	18	10		0
16-302	Roe, herring, soft, raw	JR	1	91	16.8	2.6	0	0		0.5	0.65	120	5	0.5			4	5		0
16-132	Rohu, raw	JA	0.78	79	16.6	1.4	0	0				100		1		0	0	5		0
13-882	Rosemary, dried	H	1	331	4.9	15.2	46.4		42.6	7.37		50	1280	29.3		313	0	0	307	61
13-892	Rosemary, fresh	H	1	99	1.4	4.4	13.5		12.4	2.15		15	370	8.5		91	0	0	89	18
15-869	Roulade, spinach	DR	1	182	10.1	13.3	4.5	2		7.33		269	255	1.34	32	458	1	1.4	51	4
11-1111	Rum baba, homemade	AP	1	222	3.7	7.7	33.1	19.7		1.94		59	32	0.81		7		0.2	46	1
11-940	Rusks	AK	1	396	6.5	10.7	73	23.4	2.4	4.59	0.07	88	336	6.46	2				22	0
15-629	Saag, homemade	DR	1	111	3.3	8.8	5	1.7	2.3	1.45		385	134	2.41			0	0	37	4
13-852	Saffron	H	1	310	11.4	5.9	61.5	42.4				150	110	11.1		0	0	0	0	0
13-854	Sage, dried, ground	H	1	315	10.6	12.7	42.7			7		11	1650	28.1		590	0	0	0	0
13-853	Sage, fresh	H	1	119	3.9	4.6	15.6			2.6		4	600			215	0	0		0
11-023	Sago, raw	AA	1	355	0.2	0.2	94	0		0.1		3	10	1.2		0	0	0	0	0
17-703	Salad cream	WCG	1	326	1.5	26.7	21.2	16.7	0.5			700	18	0.5	11	12	0.2	0.5	3	0
17-704	Salad cream, reduced fat	WCG	1	157	1	10.6	15.5	9.2	0.5	1.57	0.17	530								0
15-870	Salad, beetroot and onion in French dressing	DR	1	71	1.9	3.1	9.5	8.2				125				4	0	0	86	4
15-871	Salad, Greek	DR	1	131	2.7	12.6	1.9	1.8		3.32		209	62	0.32		61	0.1	0.2	19	27
15-648	Salad, green	DR	1	13	1	0.4	1.6	1.6		0.04		8	19	0.29	2	20	0	0	32	35
15-872	Salad, pasta, vegetables and mayonnaise	DR	1	150	3.7	7.9	17.5	1.9		0.76		22	24	0.65	5	328	0	0	16	21
15-873	Salad, potato, with French dressing	DR	1	111	1.5	5	15.8	2.1	1.5			93				8	0	0	17	9
15-874	Salad, potato, with mayonnaise	DR	1	239	1.6	20.6	12.7	1.5	1.2	1.57		37	8	0.37	3	28	0	0.1	17	8
15-654	Salad, potato, with mayonnaise, retail	DR	1	158	1.5	11.8	12.3	1.9	1.2			160	6	0.4	14		0.1		18	4
15-875	Salad, rice, brown	DR	1	160	3.5	7.3	21.6	5		0.85		170	21	1.19		22	0	0	22	13
15-649	Salad, rice, homemade	DR	1	168	3.1	7	24.5	4.9		1.04		171	22	0.94		22	0	0	22	13
15-876	Salad, tomato and onion	DR	1	45	0.6	2.7	4.9	4.1	1.3			44				40	0	0	18	16
15-878	Salad, Waldorf	DR	1	196	1.5	17.8	7.9	7.9		1.53		31	14	0.31		17	0	0.1	8	6
15-294	Salad, wholemeal pasta, with vegetables and mayonnaise	DR	1	131	3.1	7.5	13.8	2.6		1.1		73	16	1.1		235	0	0	17	21
19-517	Salami	MI	1	438	20.9	39.2	0.5	0.5	0.4	14.6	0.37	1530	11	1.3	15	0		2	3	
19-508	Salami snack	MI	1	504	25.1	44	1.9	1.9	0.5	16.79	0.33	1600	11	2.2		0		2	1	
19-625	Salmis of pheasant, homemade	MR	1	106	9.9	5.6	2.4	1.4				219	17	0.91				1	8	4
16-453	Salmon en croute, retail	JR	1	288	11.8	19.1	18	0.9				190	47	0.6		32	3.4	2	12	0
16-359	Salmon, farmed, flesh only, baked	J	0.87	232	25.2	14.6	0	0	0	2.76	3.1	49	11	0.45	14	17	7.3	2.5	8	0
16-357	Salmon, farmed, flesh only, grilled	J	0.87	239	24.6	15.6	0	0	0	2.95	3.31	49	11	0.45	14	18	7.8	3.4	9	0
16-484	Salmon, farmed, flesh only, grilled, weighed with bones and skin	JC	0.87	208	21.4	13.6	0	0	0	2.57	2.88	43	9	0.39	12	16	6.8	3	8	0
16-356	Salmon, farmed, flesh only, raw	J	0.93	217	20.4	15	0	0	0.2	2.77	3.25	43	10	0.33	12	16	4.7	4.4	5	0
16-358	Salmon, farmed, flesh only, steamed	J	0.87	261	23.6	18.5	0	0	0	3.5	3.93	51	11	0.39	14	21	9.3	2.1	6	0
16-483	Salmon, farmed, flesh only, steamed, fillets weighed with bones and skin	JC	0.87	227	20.5	16.1	0	0	0	3.04	3.42	45	10	0.34	12	21	9.3	2.1	6	0
16-420	Salmon, pink, canned in brine, drained	JC	0.71	138	23.6	4.8	0	0	0	0.92	1.34	352	109	0.83	18	12	13.6	4.7	19	0
16-418	Salmon, red, canned in brine, drained	JC	0.7	160	23.5	7.3	0	0	0	1.43	1.65	430	164	0.68	22	7	10.9	4.9	14	0
16-419	Salmon, red, canned in brine, skinless and boneless, drained	JC	0.72	153	23.2	6.7	0	0	0	1.28	1.5	379	6	0.6	24	10	11.8	4.5	12	0
16-412	Salmon, smoked (cold-smoked)	JC	1	184	22.8	10.1	0.5	0.5	0	2.15	2.18	1184	8	0.23	9	28	8.9	3.2	15	0
16-413	Salmon, smoked (hot-smoked)	JC	0.96	186	25.4	8.8	1.3	1.3	0	1.94	2.28	848	8	0.34	9	28	11	4.2	14	0
16-485	Salmon, wild, baked	JC	1	215	26.5	12.1	0	0	0	2.53	2.64	58	18	0.61	15	32	10.3	7	1	0
16-360	Salmon, wild, flesh only, raw	J	0.77	179	22.1	10.1	0	0	0	2.11	2.2	48	15	0.51	12	27	8.6	6.5	1	0
16-486	Salmon, wild, grilled	JC	1	210	25.9	11.8	0	0	0	2.47	2.58	56	18	0.6	14	32	10.1	7.6	1	0
16-487	Salmon, wild, steamed	JC	1	206	25.3	11.6	0	0	0	2.42	2.52	55	17	0.58	14	31	9.8	7.4	1	0
13-601	Salsify, flesh only, boiled in unsalted water	DG	1	23	1.1	0.4	8.6	1.4				5	38	0.7		3	0	0	25	1
13-334	Salsify, flesh only, raw	DG	0.59	27	1.3	0.3	10.2	1.5				5	42	0.9		3	0	0	57	3
17-367	Salt	WY	1	0	0	0	0	0	0	0		39300	10	0.3	44	0	0	0	0	0
16-010	Salted fish, Chinese, bones removed, steamed	JA		155	33.9	2.2	0	0				5560	69	1.3		0	0	5	8	0
12-467	Sambar, homemade	DR	1	49	3.1	0.9	7.7	1.9	2.4	0.17		444	27	0.81		17	0	0	11	0
19-596	Samosas, lamb, baked, homemade	MR	1	288	11.1	17.5	23.1	1.6	2.3	3.39		40	41	1.55	7	15	0.3	0.6	9	4
19-597	Samosas, lamb, deep fried in rapeseed oil, homemade	MI	1	379	8.1	31.5	16.9	1.2	1.7	3.72		29	30	1.15	7	11	0.2	0.5	7	3
15-305	Samosas, vegetable, retail	DR	1	217	5.1	9.3	30	2.7	3.5	1.09	0.77	390	65	1.5			0	0	44	
11-955	Sandwich, white bread, bacon, lettuce and tomato	AB	1	230	8.2	11.9	24.1	2.4	1.5	2.46		477	95	0.97	4	41	0.3	0.2	23	3
11-963	Sandwich, white bread, cheddar cheese and pickle	AB	1	282	12	14.4	27.7	4.6	1.5	7.42		591	321	1.01	11	157	0.4	0.7	23	0
11-964	Sandwich, white bread, chicken salad	AB	1	172	10.7	4.9	22.5	2.1	1.4	1.16		235	91	0.99	4	37	0.3	0	22	3
11-966	Sandwich, white bread, egg mayonnaise	AB	1	243	8.8	11.2	28.5	2.2	1.5	1.89		323	124	1.54	17	69	1.1	0.6	24	0
11-965	Sandwich, white bread, ham salad	AB	1	163	8.2	4.1	25	2.5	1.6	0.94		405	98	1.04	4	36	0.2	0.2	24	2
11-967	Sandwich, white bread, tuna mayonnaise	AB	1	237	12.5	10.2	25.3	2.1	1.4	1.29		350	100	1.38	7	43	0.6	1.1	15	0
14-256	Sapodilla, flesh only	FA	0.81	69	0.6	0.9	15.5	14.7				7	27	1.1		9	0	0		10
16-424	Sardines, canned in brine, drained	JC	0.58	170	22.1	9.1	0	0	0	2.61	2.5	368	679	2.73	26	10	3.3	10.8	4	0
16-440	Sardines, canned in olive oil, drained	JC	0.7	220	23.3	14.1	0	0	0	3.33	2.54	400	500	2.3	23		3.6	15	8	0
16-439	Sardines, canned in sunflower oil, drained	JC	0.7	220	23.3	14.1	0	0	0	3.21	2.51	400	500	2.3	23	11	3.6	15	8	0
16-422	Sardines, canned in tomato sauce, whole contents	JC	1	175	18.5	10.8	0.9	0.9	0	2.89	2.98	315	455	2.69	26	56	3.3	8.9	4	0
16-438	Sardines, flesh only, grilled	JC	1	172	25.4	7.8	0	0	0	2.35	1.69	174	63	1.99	101	13	5.1	10.6	9	0
16-488	Sardines, flesh only, grilled, weighed with skin and bones	JC	0.63	108	16	4.9	0	0	0	1.48	1.06	110	40	1.25	64	8	3.2	6.7	6	0
16-401	Sardines, flesh only, raw	JC	0.47	134	19.8	6.1	0	0	0	1.83	1.32	136	50	1.55	79	10	4	8.3	7	0
12-593	Sauce, cheese, packet mix, dry	BV	1	486	19.3	28.4	40.9	5.6	1.7	17.6		2700	430	0.8		165	0.5	1.3	46	0
17-628	Sauce, Chinese cook in, sweet & sour	WC	1	94	0.5	1	22.1	19.4	0.8	0		250	11	0.22	1	97	0	0	3	1
17-629	Sauce, Chinese stir fry	WC	1	92	1.4	1.3	19.9	16.7	0.9	0.12	0.09	570	15	1.12	13	20	0	0	6	2
15-879	Sauce, curry, onion, with butter, homemade	DR	1	252	1.2	24.7	6.6	4.4	1.6	15.49		228	41	1.41	14	318	0.3	0.1	6	3
15-880	Sauce, curry, onion, with vegetable oil, homemade	DR	1	298	1	30	6.5	4.2	1.6	1.96		11	36	1.44	6	2	0	0	6	3
15-751	Sauce, curry, sweet, UK type, homemade	DR	1	92	1.1	5.7	9.8	5.7		1.37		12	27	1.52	2	7	0	0	5	2
15-881	Sauce, curry, tomato and onion, homemade	DR	1	201	1.7	19.2	6.1	4.6	2	1.3		29	28	1.09		64	0	0	7	6
17-329	Sauce, dry, casserole mix	WC	1	330	9.7	3.9	68.2	12.2				5400	92	3.9			0	0		0
17-330	Sauce, dry, casserole mix, made up	WC	1	35	1.1	0.4	7.3	1.2				590	10	0.4			0	0		0
19-577	Sauce, duck a l'orange	MR	1	66	0.5	3.7	7.1	1.8		2.1		399	6	0.15	2	43	0	0	3	5
17-626	Sauce, Indian cook in, korma/tikka masala	WC	1	133	1.7	9.5	10.9	7.4	2.5	4.41	0.15	270	34	0.84	3	101	0	0	6	1
17-625	Sauce, pasta, carbonara type	WC	1	151	4.9	13	3.8	0.8	1.3	7.67	0.19	340	100	0.24	11	95	0	0	5	0
17-624	Sauce, pasta, four cheese	WC	1	129	5.1	9.7	5.8	1.9	1.3	5.73	0.14	325	169	0.13	18	95	0	0	6	0
17-618	Sauce, pasta, tomato based, for bolognese	WC	1	44	1.5	1.3	6.9	6.1	2	0.21	0.02	290	31	0.65	0	96	0	0	2	0
17-619	Sauce, pasta, tomato based, napoletana	WC	1	65	1.5	3.8	6.5	6.3	2.3	0.54	0.03	290	33	0.62	0	99	0	0	8	0
17-620	Sauce, pasta, tomato based, reduced fat	WC	1	33	1.4	0.3	6.7	5.6	2	0.06	0.02	230	31	0.65	0	96	0	0	2	0
17-621	Sauce, pasta, tomato based, with added vegetables	WC	1	46	1.4	2.1	5.7	5.1	2.4	0.29	0.02	230	24	0.6	3	79	0	0	15	4
17-827	Sauce, pasta, white, with ham and mushrooms, homemade	WC	1	129	7.3	10.6	1	1	0.4	6.6		198	124	0.29		152	0.1	0.6	16	1
17-336	Sauce, sweet and sour, take-away	WCN	1	157	0.2	3.4	32.8	27.5				150	6	6			0	0		
15-882	Sauce, tomato and mushroom, homemade	DR	1	46	1.4	2	6	4.7	1.5	0.19		6	23	0.83	4	57	0	0	17	6
17-834	Sauce, tomato based, homemade	WC	1	70	1.5	4.5	6.5	5.1	1.3	0.63		8	20	0.75	3	72	0	0	11	7
17-630	Sauce, traditional cook in, tomato based	WC	1	43	0.9	1	8.1	4.9	1.5	0.15	0.03	300	26	0.61	1	53	0	0	5	3
17-631	Sauce, traditional cook in, white sauce based	WC	1	105	1.6	8.6	5.7	2.8	2.3	1.69	0.25	370	28	0.14	4	56	0	0	7	0
17-627	Sauces, Indian cook in, other	WC	1	67	1.4	3.2	8.7	6.1	2.5	0.5	0.14	300	33	1.02	2	64	0	0	11	3
13-336	Sauerkraut	DR	0.71	9	1.1	0	1.1	1.1		0		590	50	1.2	1	3	0	0	16	10
19-468	Sausage roll, flaky pastry, ready-to-eat, retail	MI	1	352	8.4	24.1	27	1.3	3.4	10.36	0.34	577	61	1.16	2	0	0	0.2	2	2
19-643	Sausage rolls, short pastry, homemade	MI	1	395	9.9	28.8	25.6	2.1	3.3	10.65		376	102	1.02	5	1	0.5	0.5	5	3
19-653	Sausages, beef, fried in vegetable oil	MI	1	267	17.6	17.4	10.7	2.6	1.6	7.57		490	103	1.81	8	0		0.9	15	
19-489	Sausages, beef, grilled	MI	1	265	17.2	17.2	11	2.4	1.6	7.9		500	103	1.81	8	0		0.9	9	
19-656	Sausages, beef, raw	MI	1	258	12.7	19.5	8.4	2.6	1.5	7.59		380	74	1.36	9	0		1.2	12	33
19-512	Sausages, pork, chilled, fried in vegetable oil	MI	1	308	13.9	23.9	9.9	1.6	2.1	8.5	0.33	640	110	1.1	8	0	1.1	1	3	5
19-509	Sausages, pork, chilled, grilled	MI	1	294	14.5	22.1	9.8	1.5	2.3	8		640	110	1.1	8	0	1.1	1	4	5
19-654	Sausages, pork, frozen, fried in vegetable oil	MI	1	316	13.8	24.8	10	0.5	2.1	8.8		640	110	0.9	7	0		1	19	4
19-655	Sausages, pork, frozen, grilled	MI	1	289	14.8	21.2	10.5	0.5	2.3	7.6		640	110	0.9	7	0		1	19	4
19-510	Sausages, pork, raw	MI	1	309	11.9	25	9.6	2.8	2.8	9.15		470	103	0.9	7	0	0.9	1	13	7
19-662	Sausages, pork, reduced fat, fried in vegetable oil	MI	1	144	14.9	5.7	8.8	2.6	2.3	1.92		560	110	1.2	8	0		1	5	
19-511	Sausages, pork, reduced fat, grilled	MI	1	160	16.2	6.1	10.7	3.4	2.5	2.24		680	130	1.3	9	0		1	32	
19-658	Sausages, pork, reduced fat, raw	MI	1	141	14.4	5.6	8.7	3.5	2.3	2.09		500	101	1	7	0		0	6	
19-661	Sausages, premium, fried in vegetable oil	MI	1	256	17.9	19.5	2.5	1		7.54		560	180	1.1		0		1	8	8
19-513	Sausages, premium, grilled	MI	1	275	19	21.1	2.3	0.9	0.6	8.03		570	180	1.2		0		1	8	8
19-657	Sausages, premium, raw	MI	1	254	13.8	21	2.6	1.5	0.5	8.17		500	160	1		0		1	7	14
15-658	Sausages, vegetarian, baked/grilled	DR	1	179	14.9	9.4	9.2	1.3		2.33	0.19	550	136	3.1	0		0		34	0
19-319	Saveloy, unbattered, takeaway	MI	1	296	13.8	22.3	10.8	1.3		7.5		1150	81	4.5		19		0	1	
16-262	Scallops, steamed	JM	1	118	23.2	1.4	3.4	0		0.4		180	29	1.1	20	0	0	9	18	0
16-409	Scampi, coated in breadcrumbs, baked	JR	1	232	11.6	10.5	24.3	0.8	1.5	0.85	0.74	561	105	1.91	101	0	0	1.5	14	0
16-443	Scampi, coated in breadcrumbs, fried in sunflower oil	JK	1	243	10.6	13	22.2	0.7	1.4	1.15		512	96	1.74	92	0	0	1.4	13	0
16-442	Scampi, in breadcrumbs, frozen, fried in rapeseed oil	JK	1	243	10.6	13	22.2	0.7	1.4	1.02		512	96	1.74	92	0	0	1.4	13	0
11-1112	Scones, cheese, homemade	AP	1	358	10.1	16.4	45.3	1.9	2.1	7.18		659	249	1.07				0.7	11	1
11-993	Scones, fruit, retail	AP	1	338	6.5	11.2	56.2	18.9	2.9	6.3		400	150	1.5		0	0	0	6	0
11-1115	Scones, fruit, wholemeal, homemade	AP	1	322	7.7	11.1	50.8	13.9		3.65		542	106	1.58				0.3	9	1
11-958	Scones, plain, homemade	AP	1	352	7.2	12.7	55.9	5.4	2.4	4.4		635	156	1.2	12			0.4	7	1
11-827	Scones, plain, retail	AN	1	346	7.2	12.3	55.2	12.7	2.2	6.37	0.21	592	131	1.33	7	88	0	0.1	6	1
11-1113	Scones, potato, homemade	AP	1	279	4.8	13.6	36.8	1.4	1.9	4.61		653	111	0.8				0.2	10	4
11-1114	Scones, wholemeal, homemade	AP	1	319	8.2	12.3	46.6	5.6	5.8	4.08		602	111	1.44				0.3	10	1
17-835	Scotch broth, homemade	WAA	1	74	6.8	3.5	4	1.6		1.6		22	21	0.69	2	131	0.1	0.4	7	4
19-518	Scotch eggs, retail	MI	1	241	12	16	13.1	0	1.7	4.3	0.58	330	50	1.8	17	30	0.7	0.5	42	
11-1116	Scotch pancakes, homemade	AP	1	270	6.6	9.8	41.1	7.7	1.7	3.43		212	96	1.01				0.6	10	0
11-544	Scotch pancakes, retail	AP	1	270	5.6	9.6	43	21.5	1.9	0.74		418	84	1	10	102	0.6	0	6	0
16-454	Seafood selection	JR	1	87	15.6	1.5	2.9	0	0	0.3		620	52	5.6		6	0	15		0
16-415	Seafood sticks	JR	1	102	7.3	1.9	14.9	4.8	0	0.29	0.19	714	50	0.19	21	0	0	0.9	12	0
13-337	Seakale, stem only, boiled in unsalted water	DG	1	8	1.4	0	0.6	0.6		0		4	48	0.6			0	0		18
13-338	Seaweed, Irish moss, raw	DG	1	8	1.5	0.2	0	0		0		67	72	8.9			0	0		
13-339	Seaweed, kombu, dried, raw	DG	1	43	7.1	1.6	0	0		0.5		1830	900	12.7	440670	57	0	2.8		13
13-340	Seaweed, nori, dried, raw	DG	1	136	30.7	1.5	0	0		0.4		790	430	19.6	1470	2480	0	27.5		14
13-341	Seaweed, wakame, dried, raw	DG	1	71	12.4	2.4	0	0		0.3		3220	660	11.6	16830	86	0	2.5		15
11-903	Semolina, raw	AA	1	349	10.6	1.6	77.9	0.6	2.9	0.23	0.03	1	22	1.29	0	0	0	0	29	0
16-367	Sesame prawn toast, takeaway	JR	1	382	12.9	29.8	16.7	0.8	3.6	3.84	1.87	470	114	1.76	13	0	0	0.5	13	0
14-844	Sesame seeds	GA	1	598	18.2	58	0.9	0.4		10.48	0.15	20	670	10.4		1	0	0	97	0
17-836	Sev/ganthia, homemade	SNC	1	478	18.8	25.1	47.1	1.9	8.4	1.87		2	48	2.2	0	4	0	0	72	0
11-915	Sevyian, homemade	AS	1	119	3.8	3.1	20.2	13.6	1	1.86		40	106	0.29			1.1	0.1		0
13-342	Shallots, raw	DG	0.72	20	1.5	0.2	3.3	3.3		0		10	24	0.8	3		0	0	17	13
17-760	Shandy, 50% lager, homemade	QA	1	23	0.2	0	2.9	2.9	0	0		7	5	0		0	0	0	6	0
17-821	Shandy, bottled or canned	QA	1	24	0	0	5	5	0	0		7	8	0		0	0	0	1	
16-142	Shark, raw	JA		102	23	1.1	0	0		0.2		140	18	0.7				5		0
14-259	Sharon fruit, flesh only	FA	0.93	73	0.8	0	18.6	18.6		0		5	10	0.1		160	0	0	7	19
19-626	Shepherd's pie, homemade	MR	1	107	5.9	5.4	9.5	0.9	0.9	2.04		233	16	0.61	4	4	0.2	0.4	9	4
15-883	Shepherd's pie, vegetable	DR	1	114	4.5	3.9	16.1	1.5		0.3		5	17	1.63			0	0	24	6
15-655	Shepherd's pie, vegetable, retail	DR	1	101	1.9	4.9	13.3	1.7		2		210	12	0.6		127	0	0	10	4
17-236	Sherry, medium	QF	1	116	0.1	0	5.9	5.9	0	0		27	8	0.4		0	0	0	0	0
19-525	Shish kebab in pitta bread with salad	MR	1	149	13.6	4.1	15.4	1.3	1.2	1.51		300	48	1.52	3	4	0.2	1.1	30	0
19-150	Shish kebab, meat only	MR	1	206	29	10	0	0	0	3.9	0.27	510	7	2.6	6	0	0.6	3	9	0
19-627	Shish kebabs, with onions and peppers, homemade	MR	1	206	12.8	15.2	4.6	3		5.6		42	28	1.57	6	28	0.3	1	11	30
11-802	Shortbread	AM	1	515	5.3	29	62.2	15.6	2.2	17.45	0.28	321	138	1.5	3	297	0.4	0	14	0
11-837	Shortcake, caramel, chocolate covered, retail	AN	1	466	4.7	27.3	53.6	36.2	2.3	15.18	0.26	258	137	1.46		82	0	0.2	9	0
16-245	Shrimps, boiled	JK	1	117	23.8	2.4	0	0		0.4		3840	320	1.8	100		0	3	9	0
16-246	Shrimps, boiled, weighed with shells	JK	0.33	39	7.9	0.8	0	0		0.1		1270	110	0.6	33		0	1	3	0
16-247	Shrimps, canned in brine, drained	JK	0.65	94	20.8	1.2	0	0		0.2		980	110	5.1	81		0	2	15	0
16-249	Shrimps, dried	JK	1	245	55.8	2.4	0	0		0.4		4330	1200	21.3	400			5	70	0
16-248	Shrimps, frozen	JK	1	73	16.5	0.8	0	0		0.1		380	130	2.6	100	2	0	3	14	0
16-144	Skate, grilled	JA	1	79	18.9	0.5	0	0		0.1		150	50	0.6	25			8		0
16-145	Skate, grilled, weighed with bones	JA	0.74	59	14	0.3	0	0		0		110	37	0.5	19			6		0
16-143	Skate, raw	JA		64	15.1	0.4	0	0		0		120	40	0.5	20			6		0
17-096	Smartie-type sweets	SEA	1	456	5.4	17.5	73.9	70.8		10.4		58	150	1.5		11	0	0	4	0
17-747	Smoothies	PE	1	49	0.5	0.1	12.2	11.6	1	0		0			0		0	0		
16-477	Sole, flesh only, grilled, fillets weighed with skin	JA	0.77	71	16.6	0.5	0	0	0	0.12		116	22	0.4	24	0	0	0.9	8	0
12-393	Sorbet, fruit	BP	1	97	0.2	0.3	24.8	23.3	1			10	8	0.09	0	16	0	0	5	12
12-958	Souffle, cheese, homemade	CD	1	237	11.6	16.8	10.8	2.3	0.4	7.38		266	213	0.99	40			1.8	14	1
12-959	Souffle, plain, homemade	CD	1	177	7.7	11.9	10.5	2.5	0.4	4.02		158	91	0.89				1.5	13	1
17-637	Soup, broccoli and stilton, carton, chilled	WA	1	51	2.3	3.1	3.8	1.5		1.69	0.07	200	53	0.19	6	70	0	0	25	3
17-634	Soup, carrot and coriander, carton, chilled	WA	1	45	0.9	2.6	4.7	3	1	1.38		180	22	0.14	0	334	0	0	4	0
17-776	Soup, carrot and orange, homemade	WAA	1	20	0.3	0.5	3.8	3.5	1.7	0.22		11	14	0.14		749	0	0	2	1
17-850	Soup, chicken noodle, dried	WAE	1	322	17.1	4.8	56	4.4				3740	72	3.7		0	0	0		0
17-714	Soup, chicken noodle, dried, as served	WAE	1	19	1	0.3	3.2	0.3				220	4	0.2		0	0	0		0
17-695	Soup, chicken, cream of, canned	WAC	1	58	1.7	3.8	4.5	1.1	0	0.6		240	27	0.4	2	42	0	0	1	0
17-696	Soup, chicken, cream of, canned, condensed	WAC	1	85	2.6	5.8	6	1.4	0	0.8		490	41	0.5	4	103	0	0	1	0
17-652	Soup, cream of tomato, canned	WAC	1	51	0.9	2	7.8	5.5	0.6	0.27	0.15	245	14	0.23	2	25	0	0	14	1
17-794	Soup, French onion, homemade	WAA	1	41	0.9	2.2	5	3.7	1.3	0.19		231	19	0.21	0	1	0	0	5	1
17-795	Soup, gazpacho, homemade	WAA	1	46	0.8	3.6	2.9	2.5		0.5		128	12	0.4		29	0	0	12	11
17-796	Soup, goulash, homemade	WAA	1	106	7.7	5.8	7.2	1.9	1.2	1.1		545	15	0.99	6	32	0.2	0.6	10	8
17-653	Soup, instant, dried, as purchased	WAE	1	384	5.9	13.4	64.1	17.4	5.6	8.7	0.03	2376	99	1.26		118	0	0	6	0
17-660	Soup, instant, dried, as served	WAE	1	37	0.6	1.3	6.2	1.7	0.5	0.84	0	229	10	0.12		11	0	0	1	0
17-698	Soup, lentil, canned	WAC	1	46	3.1	0.2	8.5	1.2				200	11	0.8			0	0		0
17-808	Soup, lentil, homemade	WAA	1	121	5.9	4.8	14.6	1.7		2.81		58	37	1.93		89	0	0	6	1
17-699	Soup, low calorie, canned	WAC	1	33	0.9	0.7	6.2	2.4	0.7	0.2		170	13	0.3			0	0	10	0
17-711	Soup, minestrone, canned	WA	1	31	1.1	0.2	6.6	1.8	0.9	0.1		200	18	0.3	1	61	0	0	5	2
17-810	Soup, minestrone, homemade	WAA	1	60	2.1	2.3	7.6	1.4		0.64		389	16	0.5	1			0	11	6
17-813	Soup, mulligatawny, homemade	WAA	1	90	1.9	6.4	8.1	2.9	0.8	3.68		464	19	0.89		272	0.1	0	4	1
17-635	Soup, mushroom, carton, chilled	WA	1	48	1.5	2.7	4.9	1.4	0.3	1.43	0.05	280	24	0.38	5	43	0	0	5	0
17-713	Soup, mushroom, cream of, canned	WAC	1	46	1.1	3	3.9	0.8		0.5		230	30	0.3	3	43	0	0	2	0
17-700	Soup, oxtail, canned	WAC	1	44	2.4	1.7	5.1	0.9		0.6		220	40	1	1	0	0	0	1	0
17-829	Soup, pea and ham, homemade	WAA	1	73	4.1	2.2	9.8	1.5		1.07		235	14	0.99		183	0	0		2
17-831	Soup, potato and leek, homemade	WAA	1	56	1.5	2.2	6.2	1.5		1.32		47	30	0.34		32	0	0.2	11	3
17-636	Soup, tomato, carton, chilled	WA	1	37	0.9	1.9	4.3	3.3	1.4	0.86	0.03	198	17	0.31	0	72	0	0	4	0
17-712	Soup, vegetable, canned	WAC	1	39	1.4	0.6	7.4	2.6				230	12	0.4		3	0	0	10	0
17-684	Soup, vegetable, homemade	WAA	1	55	1	4.2	3.7	1.8		2.41		315	14	0.33		245	0	0	6	2
17-721	Soy sauce, light and dark varieties	WCN	1	79	3	0	17.9	16.4	0	0		5500	17	2.4		0	0	0	11	0
19-628	Spaghetti bolognese, homemade	MR	1	151	8.1	6.1	17.2	1.8	1.2	2.15		92	22	0.88	3	58	0.2	0.5	8	2
19-542	Spaghetti bolognese, retail, meat and sauce only, reheated	MR	1	108	9.3	5.7	5.3	3		2.3	0.13	290	21	1.3						0
19-524	Spaghetti bolognese, retail, reheated, with spaghetti	MR	1	126	6.6	2.8	20	1.9		1.06		182	24	0.92						0
13-550	Spinach, baby, boiled in unsalted water	DG	1	20	3.2	0.7	0.2	0	1.2	0.19		42	166	2.63	5	362	0	0	135	22
13-521	Spinach, baby, raw	DG	1	16	2.6	0.6	0.2	0	1	0.08		30	119	1.89	4	260	0	0	161	29
17-417	Spinach, dried	DI	1	211	24.3	6.9	13.8	12.9		0.9		1220	1480	18.2	17		0	0	0	0
13-458	Spinach, frozen, boiled in unsalted water	DG	1	21	3.1	0.8	0.5	0.3		0.1		16	150	1.7	2	1101	0	0	52	6
13-573	Spinach, mature, boiled in unsalted water	DG	1	19	2.2	0.8	0.8	0.8		0.1		120	160	1.6	2	640	0	0	81	8
13-572	Spinach, mature, raw	DG	0.81	25	2.8	0.8	1.6	1.5		0.1		140	170	2.1	2	589	0	0	114	26
17-247	Spirits, 40% volume	QK	1	222	0	0	0	0	0	0		0	0	0	0	0	0	0	0	0
16-219	Sprats, fried	JC	1	415	24.9	35	0	0		5.3		240	120	1.4	80	74		9		0
16-220	Sprats, fried, weighed with bones	JC	0.6	249	14.9	21	0	0		3.2		140	72	0.8	48	44		5		0
16-218	Sprats, raw	JC	0.68	172	18.3	11	0	0		2.2	2.68	200	97	1.1	64	60	13	7		0
13-350	Spring greens, boiled in unsalted water	DG	1	20	1.9	0.7	1.6	1.4		0.1		10	75	1.4		378	0	0	66	77
13-348	Spring greens, raw	DG	0.84	33	3	1	3.1	2.7		0.1		20	210	3		438	0	0	92	180
13-352	Spring onions, bulbs and tops, raw	DG	0.69	23	2	0.5	3	2.8		0.1		7	39	1.9		105	0	0	54	26
13-351	Spring onions, bulbs only, raw	DG	0.31	35	0.9	0	8.5	8.5		0		13	140	1.2		0	0	0	17	25
19-327	Spring rolls, meat, takeaway	MR	1	242	6.5	16.4	18.2	1.8	2	3.81	1	485	32	1.23		29		0.4	3	0
13-354	Squash, acorn, baked	DG	1	56	1.1	0.1	12.6	1.6		0		4	44	0.9		43	0	0	19	11
13-353	Squash, acorn, raw	DG	0.76	40	0.8	0.1	9	1		0		3	33	0.7		34	0	0	17	11
13-644	Squash, butternut, baked	DG	1	39	1.4	0.2	8.4	8.4	2.1	0		0	35	0.22	3	124	0	0	9	1
13-643	Squash, butternut, boiled in unsalted water	DG	1	24	0.9	0.1	5.1	5.1	1.3	0		0	21	0.13	1.6	75	0	0	6	1
13-355	Squash, butternut, raw	DG	0.82	36	1.1	0.1	8.3	4.5		0		4	48	0.7		605	0	0	27	21
13-358	Squash, spaghetti, baked	DG	1	23	0.7	0.3	4.3	3.4		0.1		18	21	0.3		11	0	0	8	3
13-357	Squash, spaghetti, raw	DG	0.75	26	0.6	0.6	4.6	3.6		0.1		17	23	0.3		5	0	0	12	2
16-267	Squid, dried	JM	1	313	63.3	4.6	4.8	0		1		940	55	4						0
16-263	Squid, raw	JM		81	15.4	1.7	1.2	0		0.4		110	13	0.5	20	15	0	3	13	0
14-059	Star fruit	FA	0.97	32	0.5	0.3	7.3	7.1		0.1		2	5	0.6		6	0	0		31
19-630	Steak and kidney pudding, homemade	MI	1	210	10.7	10.9	18.6	0.8		5.76		87	32	1.41	9	14		1.7	12	1
19-473	Stew, beef, homemade	MR	1	105	11.9	4.6	4.8	2	1.1	1.53		259	15	1.17	7	297	0.4	0.8	3	0
19-550	Stew, beef, made with lean beef, homemade	MR	1	93	12.2	3.1	4.8	2	1.1	0.86		260	15	1.22	6	297	0.4	0.8	3	0
19-590	Stew, beef, with dumplings, homemade	MR	1	190	10.1	10	16.2	1.6		4.83		240	52	1.11	5	223	0.3	0.6	4	0
19-479	Stew, Irish, homemade	MR	1	119	7.3	6.2	9.4	1.9	1.5	2.89		115	14	0.69	3	274	0.1	0.6	4	3
19-585	Stew, Irish, made with lean lamb, homemade	MR	1	107	7.6	4.9	8.6	1.8	1.5	2.23		26	13	0.67	6	274	0.1	0.6	8	3
19-460	Stir-fry beef with green peppers and blackbean sauce, takeaway	MR	1	103	10.5	5.6	2.7	1		1.37	0.15	577	16	1.2	9	40				6
17-515	Stock cubes, beef	WY	1		16.8	9.2			0	3.51	0.25	14560	40	1.2			0			0
17-726	Stock cubes, chicken	WY	1		15.4	15.4			0.6			16300	120	4.9			0			0
17-774	Stock cubes, chicken, made up with water	WY	1		0.5	0.5			0			579	4	0.17			0			0
17-727	Stock cubes, vegetable	WY	1		13.5	17.3			1.8			16800	47	2.8			0	0		0
17-680	Stock gel	WY	1	163	6.7	3.6	27.8	5.7	1.8	1.74		6450					0			0
17-681	Stock, chicken, ready made, retail	WY	1	12	2.3	0.2	0.2	0.1	0.3	0.1		225					0			0
17-767	Stout, Guinness	QA	1	37	0.4	0	3.2	3.2	0	0		6	4	0.2		0	0	0	6	0
14-324	Strawberries, raw	FA	0.94	30	0.6	0.5	6.1	6.1	3.8	0.04		1	17	0.25	1	0	0	0	61	57
11-919	Strudel, fruit filled, retail, frozen	AS	1	241	2.7	13.5	29.1	10.6	5.4	5.02	0.41					13	0	0		
17-371	Stuffing mix, dried	AT	1	338	9.9	5.2	67.2	4.4		2.4		1460	960	5.1		0	0	0		0
17-372	Stuffing mix, dried, assorted flavours, made up	AT	1	97	2.8	1.5	19.3	1.3		0.8		420	280	1.5		0	0	0		0
11-1000	Stuffing, sage and onion, homemade	AT	1	253	5.6	13.3	29.4	5.4		4.15		263	68	1.09				0.4	10	1
17-011	Suet, shredded	OF	1	826	0	86.7	12.1	0.2		49.9		0	0	0	5	64	0	0	0	0
17-759	Suet, vegetable, reduced fat	OF	1	718	2.5	65.7	31.1	1.4	1.3	32.8		10	0	0	0	0	0	0	0	0
14-076	Sugar apple, flesh only	FA	0.51	69	1.6	0.3	16.1	14.9				7	21	0.6		1	0	0		36
17-060	Sugar, brown	SC	1	380	0.1	0	101.3	101.3	0	0		31	56	1.7	0	0	0	0	0	0
17-061	Sugar, Demerara	SC	1	394	0.5	0	104.5	104.5	0	0		5	29	0.9	0	0	0	0	0	0
17-062	Sugar, icing	SC	1	393	0	0	104.9	103.8	0	0		12	2	0.5	0	0	0	0	0	0
17-063	Sugar, white	SC	1	394	0	0	105	105	0	0		5	10	0.2	0	0	0	0	0	0
14-263	Sultanas	FA	1	275	2.7	0.4	69.4	69.4				19	64	2.2		2	0	0	27	0
14-845	Sunflower seeds	GA	1	576	19.8	47.5	18.6	1.7		6.58	0.09	3	110	6.4		3	0	0		0
14-846	Sunflower seeds, toasted	GA	1	602	20.5	49.2	19.3	1.8		6.8	0.1	3	110	6.6		3	0	0		0
16-361	Sushi, salmon nigiri	JR	1	152	8.7	2.5	25.2	3.2	1.2	0.48	0.52	360	10	0.2	4	2	2.5	0.5	6	0
16-362	Sushi, tuna nigiri	JR	1	170	8.4	2.5	30.3	4.7	1.2	0.68	0.31	331	8	0.28	4		3.6	0.7	3	0
15-617	Sushi, vegetable	DR	1	148	3.4	1.3	32.8	7	1.6			521	23	0.52	20	27	0	0	6	4
13-650	Swede, flesh only, boiled in unsalted water	DG	1	26	0.7	0.1	5.8	5.7	3	0		4	37	0.16	0	4	0	0	19	15
13-359	Swede, flesh only, raw	DG	0.73	24	0.7	0.3	5	4.9		0		15	53	0.1		58	0	0	31	31
19-324	Sweet and sour chicken, takeaway	MR	1	194	7.6	10	19.7	10.7		1.29		259	35	2.38		25	0.6	0	2	0
19-304	Sweet and sour pork, battered, takeaway	MR	1	240	7.8	13.9	22.4	11.5	1.2	2.33	0.84	249	48	2.26						
19-485	Sweet and sour pork, homemade	MR	1	176	12.7	8.3	11.6	7.8		1.99		282	15	0.84	5	26	0.5	0.5	9	14
15-884	Sweet potato and onion layer	DR	1	124	3.4	1.8	23.3	6.8		1.04		66	87	0.71	13	544	0	0.3	10	10
13-672	Sweet potato, baked	DG	1	115	1.6	0.4	27.9	14.5	5.2	0.2		52	31	0.9	3	855	0	0	9	23
13-646	Sweet potato, flesh only, boiled in unsalted water	DG	1	58	1.7	0.2	13	9.4	2.7	0.07		37	58	0.53	2	927	0	0	6	3
13-463	Sweet potato, raw, flesh only	DG	0.84	87	1.2	0.3	21.3	5.7		0.1		40	24	0.7	2	655	0	0	17	23
13-671	Sweet potato, steamed	DG	1	84	1.1	0.3	20.4	8.4	2.7	0.1		35	20	0.7	2	625	0	0	8	17
13-647	Sweet potato, wedges, flesh and skin, baked in rapeseed oil	DG	1	139	2.9	3.9	24.7	18.8	5.2	0.43		69	109	1	3	855	0	0	11	5
18-422	Sweetbread, lamb, fried in corn oil	MG	1	217	28.7	11.4	0	0				52	27	1.8		0	0	3	9	23
18-421	Sweetbread, lamb, raw	MG	1	131	15.3	7.8	0	0		3		75	8	1.7		0	0	6	13	18
13-529	Sweetcorn kernels, canned in water, drained	DG	0.87	78	2.6	1.7	13.9	7.5	3.1	0.27		1	3	0.34	0	7	0	0	45	24
13-634	Sweetcorn, baby, boiled in unsalted water	DG	1	31	2.2	0.6	4.6	3.8	2.4	0.13	0.04	0	11	0.25	1	3	0	0	160	3
13-635	Sweetcorn, baby, stir-fried in rapeseed oil	DG	1	84.25	2.5	6	5.4	4.5	2.8	0.49	0.55	0	13	0.29	1	3	0	0	187	4
13-609	Sweetcorn, dried	DI	1	251	13.4	7.1	35.5	9.4		0.93		4	15	2.42			0	0	0	0
13-623	Sweetcorn, kernels, 'on-the-cob', raw, weighed with core	DG	0.59	36	2	1.1	4.8	1.2		0.12		0	2	0.41		2	0	0	24	5
13-508	Sweetcorn, kernels, boiled 'on the cob' in unsalted water	DG	0.59	67	3.6	1.9	9.5	2.5	5.1	0.25		0	4	0.65	0	5	0	0	24	4
13-606	Sweetcorn, kernels, boiled 'on the cob' in unsalted water, weighed with core	DG	0.59	39	2.1	1.1	5.6	1.5	3	0.15		0	2	0.38	0	3	0	0	16	4
13-622	Sweetcorn, kernels, raw	DG	1	60	3.4	1.8	8.1	2		0.2		1	3	0.7		4	0	0	41	8
17-101	Sweets, boiled	SEC	1	327	0	0	87.1	86.7	0	0		25	5	0.4		0	0	0	0	0
17-647	Sweets, chew sweets	SEC	1	377	0.9	6	85.1	54.5	0	3.57	0.01	30	3	0.1		25	0	0	0	
17-828	Sweets, sherbert	SEC	1	355	0.6	0	93.9	93.9	0	0			42	0.2		0	0	0	0	0
16-222	Swordfish, flesh only, grilled	JC	1	139	22.9	5.2	0	0		1.2		170	5	0.6				5		0
16-223	Swordfish, flesh only, grilled, weighed with bones and skin	JC	0.89	123	20.4	4.6	0	0		1.1		150	5	0.6				5		0
16-221	Swordfish, flesh only, raw	JC		109	18	4.1	0	0		0.9		130	4	0.5				4		0
17-064	Syrup, corn, dark	SC	1	282	0	0	76.6	28.1		0		160	18	0.4	0	0	0	0	0	0
17-065	Syrup, golden	SC	1	298	0.3	0	79	79	0	0		270	16	0.4	0	0	0	0	0	0
16-335	Szechuan prawns with vegetables, takeaway	JR	1	83	7.8	4.7	2.5	0.8	1.2	0.66	0.35	536	40	1.13		95			12	2
15-885	Tabouleh	DR	1	119	2.6	4.6	17.2	0.7		0.29		4	27	1.82		43	0	0		13
14-847	Tahini paste	GA	1	607	18.5	58.9	0.9	0.4		8.4		20	680	10.6		1	0	0	99	0
14-264	Tamarillos, flesh and seeds	FA	0.93	28	2	0.3	4.7	4.7		0.1		1	10	0.8		155	0	0		23
14-265	Tamarind	FA	0.41	238	2.3	0.3	56.5			0.1		15	77	1.8		2	0	0		3
13-855	Tamarind leaves, fresh	H	1	115	5.8	2.1	18.2						300	5.2		42	0	0		3
13-856	Tamarind pulp, flesh only	H	1	273	3.2	0.3	64.5	64.5					110	4.2		10	0	0		5
13-375	Tannia, raw	DG	0.8	107	1.3	0.4	24.5	0.2				4	14	0.6		5	0	0		16
11-027	Tapioca, raw	AA	1	359	0.4	0.1	95	0		0		4	8	0.3		0	0	0	0	0
16-449	Taramasalata	JR	1	517	3.2	52.9	7.4	1.2	0.3	4.1		450	21	0.4				3	4	1
13-380	Taro leaves, raw	DG	0.7	35	4.4	0.9	2.6	2.2		0.2		3	110	2.3		1160	0	0	39	52
13-381	Taro leaves, steamed	DG	1	19	2.4	0.5	1.4	1.2		0.1		2	86	1.2		640	0	0	27	35
13-377	Taro, baked	DG	1	130	1.7	0.2	32.4	1.4				5	33	1		8	0	0		7
13-378	Taro, boiled in unsalted water	DG	1	91	1.2	0.2	22.4	0.9				3	27	0.8		5	0	0		7
13-376	Taro, raw	DG	0.66	106	1.4	0.2	26.2	1.1				4	25	0.8		6	0	0		13
13-379	Taro, steamed	DG	1	99	1.3	0.2	24.5	1				4	25	0.7		6	0	0		7
13-858	Tarragon, dried, ground	H	1	295	22.8	7.2	42.8					62	1140	32.3		420	0	0	0	0
13-857	Tarragon, fresh	H	1	49	3.4	1.1	6.3					9	170			62	0	0		2
11-1028	Tart, bakewell, homemade	AS	1	454	6.9	30.4	40.8	22.7	1.5	8.8		212	75	1.1				0.4	11	2
11-1058	Tart, custard, large, homemade	AP	1	275	5.8	17.4	25.2	5.9	1.7	6.63		149	105	0.68	20	23	0.3	0.7	6	2
11-1093	Tart, mincemeat, one crust, homemade	AP	1	385	3.1	17.9	56.4	37.6				120	60	0.84	4	1	0	0	6	0
17-722	Tartare sauce	WCN	1	299	1.3	24.6	17.9	16.2	0.6			1080	15	0.5	8	49	0.2	0	4	2
11-1123	Tartlets, strawberry, homemade	AP	1	202	2.4	10.1	27.2	7.7	2.2	6.18		86	31	0.56	5	124	0.1	0	22	19
11-845	Tarts, bakewell, iced, retail	AS	1	411	3.1	16.8	65.9	45.2	1.1	6.94	0.54	132	69	0.58	0	0	0	0.1	6	1
12-461	Tarts, custard, individual	BR	1	263	6.7	14.3	28.7	14.2	1.1	5.87	0.35	114	92	0.73	20	72	0	0	13	0
11-1085	Tarts, jam, homemade	AP	1	382	3.4	16.8	58	37.4		6.25		135	49	0.64	4	0	0	0	3	6
11-1086	Tarts, jam, wholemeal, homemade	AP	1	366	4.2	14	59.6	37.4		8.54		134	20	0.91	10	172	0.1	0	9	5
17-165	Tea, black, infusion, average	PAA	1	0	0.1	0	0	0	0	0		0	0	0	0	0	0	0	3	0
17-167	Tea, black, infusion, strong	PAC	1	0	0.1	0	0	0		0		0	0	0	0	0	0	0	5	0
17-166	Tea, black, infusion, weak	PAC	1	0	0.1	0	0	0		0		0	0	0	0	0	0	0	1	0
17-170	Tea, Chinese, leaves, infusion	PAC	1	1	0.1	0	0.2	0		0		0	2	0.1	0	0	0	0		0
17-171	Tea, green, infusion	PAC	1	0	0.1	0	0	0	0	0		1	2	0.1	0	0	0	0	0	3
17-172	Tea, herbal, infusion	PAC	1	1	0	0	0.2	0	0	0		0	2	0.1	0	0	0	0	1	0
17-169	Tea, infusion, average, with semi-skimmed milk	PAC	1	7	0.5	0.2	0.7	0.7		0.1		7	16	0	2	3	0	0	3	0
17-168	Tea, infusion, average, with whole milk	PAC	1	8	0.4	0.4	0.5	0.5		0.3		6	13	0	2	6	0	0	3	0
13-118	Tempeh	DB	1	166	20.7	6.4	6.4	0.9				6	120	3.6		5	0	0.1	76	0
15-886	Tempeh burgers, fried in vegetable oil	DR	1	188	8.3	7.9	22.2	1	1.3			130	41	1.38		9	0.2	0.2	27	0
13-883	Thyme, dried, ground	H	1	276	9.1	7.4	45.3	1.7	37	2.7		55	1890	123.6		380	0	0	274	50
13-893	Thyme, fresh	H	1	95	3	2.5	15.1	0.6	12.3	1.2		18	630			125	0	0	91	17
14-848	Tigernuts	GA	1	403	4.3	23.8	45.7	16.1		4		1	48	3.2		0	0	0		6
16-154	Tilapia, raw	JA	0.37	85	17.8	1.5	0	0		0.3		52	120	1.9			0	2		0
15-626	Tinda subji, homemade	DR	1	95	1.6	8.1	4.1	4.1	2.8	0.83		408	34	0.6		23	0	0	6	1
12-476	Tiramisu	BR	1	244	4.2	14	27.1	21.1	1	8.61	0.08	67	59	0.4	30	73		0.4	10	0
19-635	Toad in the hole, homemade	MR	1	285	12	17.9	20.2	3.3	2.4	6.56		334	126	1.15	22	26	1.1	1.2	10	3
19-636	Toad in the hole, made with skimmed milk and reduced fat sausages, homemade	MR	1	175	13.6	5.2	19.7	3.8	2.1	1.82		353	126	1.21	22	20		0.7	9	
17-646	Toffees, mixed	SEC	1	387	2.1	15.9	62.9	39.1	0	8.6	0.05	312	85	0.3	20	0		0.2	1	0
15-887	Tofu burger, baked	DR	1	115	7.3	4	13.2	2.6		0.51		211	330	1.64		164	0	0	16	0
15-888	Tofu spread	DR	1	208	4.4	20.1	2.4	2.3		1.61		246	248	0.96		54	0	0.1	15	3
13-570	Tofu, soya bean, steamed	DB	1	73	8.1	4.2	0.7	0.3		0.5		4		1.2		0	0	0	15	0
13-571	Tofu, soya bean, steamed, fried	DB	1	261	23.5	17.7	2	0.9				12		3.5		0	0	0	27	0
13-382	Tomato juice	PE	1	14	0.8	0	3	3		0		230	10	0.4	2	33	0	0	10	8
17-709	Tomato ketchup	WCN	1	115	1.6	0.1	28.6	27.5	0.9	0		800	13	0.3		79	0	0	1	2
13-531	Tomato puree	DG	1	67	4.4	0.2	12.9	12.9	4.7	0.04	0.02	49	45	1.45		292	0	0	39	43
50-1173	Tomato sauce, homemade	WCN	1	89	2.2	5.5	8.6	4		1.8		340	19	0.6	5	204	0.3	0	9	8
13-530	Tomatoes, canned, whole contents	DG	1	19	1.1	0.1	3.8	3.8	0.8	0.01		5	11	0.57	3	55	0	0	11	11
13-519	Tomatoes, cherry, raw	DG	0.99	22	1.1	0.5	3.6	3.6	1.3	0.1		4	10	0.34	2	80	0	0	24	15
13-603	Tomatoes, standard, fried in corn oil	DG	1	89	0.8	7.7	4.5	4.5	1.5	1.12		3	11	0.37	3	87	0	0	15	23
13-602	Tomatoes, standard, fried in rapeseed oil	DG	1	89	0.8	7.7	4.5	4.5	1.5	0.53		3	11	0.37	3	87	0	0	15	23
13-518	Tomatoes, standard, grilled, flesh and seeds only	DG	0.9	17	0.6	0.2	3.4	3.4	0	0.04		2	10	0.26	2	59	0	0	14	30
13-517	Tomatoes, standard, raw	DG	0.99	14	0.5	0.1	3	3	1	0.03		2	8	0.24	2	58	0	0	23	22
15-321	Tomatoes, stuffed with rice	DR	1	212	2.1	13.4	22.2	7.7		2		89	24	0.7	4	91	0	0	8	7
15-889	Tomatoes, stuffed with vegetables	DR	1	95	1.7	6	8.9	7.4	2.6	0.47		5	17	0.56		9	0	0	21	17
18-423	Tongue, lamb, raw	MG	0.57	193	15.3	14.6	0	0				420	6	2.2		0	0	7	4	7
18-424	Tongue, ox, meat only, pickled, raw	MG	0.6	220	15.7	17.5	0	0				1210	7	4.9		0	0	5	6	3
18-425	Tongue, ox, meat only, pickled, stewed	MG	1	293	19.5	23.9	0	0				1000	31	3		0	0	4	5	2
18-426	Tongue, ox, meat only, stewed	MG	1	242	19.4	18.3	0	0				860	9	2.5		0		4	11	3
18-427	Tongue, sheep, meat only, stewed	MG	1	289	18.2	24	0	0				80	11	3.4		0	0	7	4	6
17-736	Tonic water	PCA	1	22	0	0	5.9	5.9	0	0		4	1	0	0	0	0	0	0	0
17-670	Topic/Snickers and own brand equivalents	SEA	1	479	7.5	28.2	52.1	46.1	2.8	9.15	0.05	187	101	1.89		11		0	11	0
15-625	Tori ki subji, homemade	DR	1	108	1.9	9.5	3.9	3.9	3	1.03		459	36	1.18		31	0	0	10	2
12-408	Torte, fruit	BR	1	258	3.8	15.5	27.7	17.4	1.2	9.35	0.14	88	66	0.3		112	0	0	3	0
17-644	Tortilla chips fried in sunflower oil	SN	1	504	7.2	27.4	60.8	2.5	5.9	2.89	0.07	636	103	1.5		35	0	0	10	0
11-925	Tortilla, wheat, soft	AF	1	285	7.8	5.7	53.9	2	3.6	2.5	0.55	622	148	1.6	0	0	0	0	8	0
14-849	Trail mix	GA	1	432	9.1	28.5	37.2	37.1	5.1			27	69	3.7		8	0	0	25	0
11-1126	Treacle tart, homemade	AS	1	380	3.8	15.9	59.2	33.8	1.7	5.84		258	56	0.84		0		0	2	1
17-826	Treacle, black	SC	1	257	1.2	0	67.2	66.8	0	0		180	550	14		0	0	0	0	0
12-409	Trifle, fruit, retail	BR	1	164	2.6	9	19.5	15.3	2.4	5.56	0.07	65	73	0.24	37			0.2	8	0
12-600	Trifle, homemade	BR	1	167	2.7	7.9	21.6	16.7		4.42		76	62	0.3		127	0.2	0.2	7	5
12-601	Trifle, with Dream Topping	BR	1	152	2.8	5.9	22.1	17.1		3.37		78	65	0.31		89	0.1	0.2	7	5
19-637	Tripe and onions, stewed, homemade	MR	1	93	8.4	1.4	9.4	4.8	1	0.77		64	123	0.38		12	0	0.5	8	3
18-428	Tripe, dressed, raw	MG	1	33	7.1	0.5	0	0		0.2		50	52	0.2		0	0	0	7	3
50-502	Tripe, dressed, stewed in milk	MG	1	100	14.8	4.5	0	0		2.4		73	150	0.7		0	0	0	1	3
16-224	Trout, brown, raw	JC		112	19.4	3.8	0	0				56	9	1.5						0
50-629	Trout, brown, steamed	JC	1	135	23.5	4.5	0	0		1		88	36	1	16	39		4.9		0
50-630	Trout, brown, steamed, weighed with bones	JC	0.66	89	15.5	3	0	0		0.7		58	24	0.7	11	26		3.2		0
16-489	Trout, rainbow, baked, flesh only, fillets weighed with bones and skin	JC	0.87	131	20.7	5.3	0	0	0	1.25	1.5	81	16	0.35	7	38	7.1	2.7	10	0
16-396	Trout, rainbow, flesh only, baked	JC	0.71	150	23.8	6.1	0	0	0	1.44	1.72	93	19	0.4	8	44	8.2	3.1	11	0
16-395	Trout, rainbow, flesh only, raw	JC	0.7	127	19.9	5.3	0	0	0	1.21	1.41	110	21	0.28	5	25	7.9	2.8	9	0
17-098	Truffles, mocha, homemade	SEA	1	488	6.2	24.9	63.8	62.9		15		37	92	2	18	42	1.2	0	13	1
17-837	Truffles, rum, homemade	SEA	1	529	6	32.9	54.2	53.4		19.02		51	45	2.53	18	147	0.5	0.7	23	0
16-416	Tuna, canned in brine, drained	JC	0.62	109	24.9	1	0	0	0	0.3	0.32	293	10	1.51	12	26	1.1	3.4	3	0
16-417	Tuna, canned in sunflower oil, drained	JC	0.62	159	25.4	6.4	0	0	0	0.78	0.18	368	11	1.19	12	26	1.1	3.4	3	0
16-400	Tuna, flesh only, baked	JC	0.76	136	32.3	0.8	0	0	0	0.29	0.11	63	11	0.93	23	78	3.1	2.2	5	0
16-399	Tuna, flesh only, raw	JC	0.76	107	25.2	0.7	0	0	0	0.21	0.09	66	4	0.72	18	76	3.2	2.2	4	0
16-156	Turbot, flesh only, grilled	JA	1	122	22.7	3.5	0	0		0.9		9	62	0.6		0	0	0		0
16-157	Turbot, flesh only, grilled, weighed with bones and skin	JA	0.62	76	14.1	2.1	0	0		0.5		6	38	0.4		0	0	0		0
16-155	Turbot, flesh only, raw	JA		95	17.7	2.7	0	0		0.7		68	49	0.5		0	0	2		0
19-638	Turkey and pasta bake, homemade	MR	1	130	12	5.6	7.2	2	1	2.49		142	76	0.54	12	42	0.1	0.5	11	7
19-543	Turkey slices	MI	1	114	23	1.9	1.2	0.4	0	0.6		590	6	0.4	5	0	0.2	0	8	0
18-356	Turkey, breast, fillet, grilled, meat only	MCO	1	155	35	1.7	0	0	0	0.6	0.04	90	5	0.6	8	0	0.4	1	7	0
18-348	Turkey, dark meat, raw	MCO	1	104	20.4	2.5	0	0	0	0.8		90	7	1	5	0	0.4	2	28	0
18-358	Turkey, dark meat, roasted	MCO	1	177	29.4	6.6	0	0	0	2		110	17	1.2	8	0	0.3	2	20	0
18-365	Turkey, drumsticks, roasted, meat and skin	MCO	1	186	27.4	8.5	0	0		2.6		105	15	1.4	8	5	0.5	1	19	0
18-366	Turkey, drumsticks, roasted, meat and skin, weighed with bone	MCO	0.72	134	19.7	6.1	0	0		1.8		75	11	1	6	0	0.4	1	14	0
18-364	Turkey, drumsticks, roasted, meat only	MCO	1	162	27.5	5.8	0	0		1.7		105	15	1.4	7	0	0.5	2	20	0
18-349	Turkey, light meat, raw	MCO	1	105	24.4	0.8	0	0	0	0.3		50	4	0.3	6	0	0.3	1	9	0
18-359	Turkey, light meat, roasted	MCO	1	153	33.7	2	0	0	0	0.7		50	6	0.5	8	0	0.1	1	18	0
18-350	Turkey, meat, average, raw	MCO	1	105	22.6	1.6	0	0	0	0.5		68	5	0.6	6	0	0.3	2	17	0
18-361	Turkey, meat, average, roasted	MCO	1	166	31.2	4.6	0	0	0	1.4		90	11	0.8	8	0	0.3	1	17	0
18-354	Turkey, mince, stewed	MCO	1	176	28.6	6.8	0	0		2	0.2	45	15	1.4	8	0	0.5	2	4	0
18-360	Turkey, self-basting, light meat, roasted	MCO	1	163	31.7	4	0	0		1.2		90	7	0.4	6	0	0.4	1	11	0
18-362	Turkey, skin, dry, roasted	MCO	1	481	29.9	40.2	0	0	0	13.2		110	20	1.6						0
18-363	Turkey, skin, moist, roasted	MCO	1	372	21.6	31.7	0	0		10.5		120	13	1.3						0
18-351	Turkey, skin, raw	MCO	1	332	14	30.7	0	0		10.1	0.9	67	11	0.7	8	53	0.8		3	0
19-640	Turkey, stir-fried with vegetables, homemade	MR	1	82	11.1	2.3	3.6	2.1		0.34		190	17	0.89		40	0.1	0.1	16	22
18-357	Turkey, strips, stir-fried in corn oil	MCO	1	164	31	4.5	0	0	0			60	5	0.4	7	0	0.3	1	8	0
18-355	Turkey, thighs, diced, casseroled, meat only	MCO	1	181	28.3	7.5	0	0	0	2.5	0.16	65	12	2	8	0	0.5	2	21	0
18-352	Turkey, whole, raw	MCO	1	133	21.6	5.2	0	0		1.7		70	6	0.6	6	7	0.4	1	16	0
18-353	Turkey, whole, raw, weighed with bone	MCO	0.7	93	15.1	3.6	0	0		1.1		50	4	0.4	4	5	0.3	1	11	0
18-367	Turkey, whole, roasted, meat and skin	MCO	1	190	30.9	7.4	0	0		2.3		90	12	0.9	8	5	0.4	1	16	0
18-368	Turkey, whole, roasted, meat and skin, weighed with bone	MCO	0.65	124	20.1	4.8	0	0		1.5		60	8	0.6	5	0	0.3	1	10	0
17-593	Turkish delight, with nuts, homemade	SEC	1	348	4.1	2.6	82	81.8		0.35		85	22	0.4	0	1	0	0	3	0
17-122	Turkish delight, without nuts	SEC	1	295	0.6	0	77.9	68.6	0	0		31	10	0.2	0	0	0			0
13-861	Turmeric, ground	H	1		6.7	7				2.9		31	170	39.5		3	0	0	0	0
13-392	Turnip tops, boiled in unsalted water	DG	1	13	2.7	0	0.2	0.1				7	98	3.1		1000	0	0	120	40
13-391	Turnip, boiled in unsalted water	DG	1	12	0.6	0.2	2	1.9		0		28	45	0.2		3	0	0	8	10
13-389	Turnip, flesh only, raw	DG	0.75	23	0.9	0.3	4.7	4.5		0		15	48	0.2		3	0	0	14	17
17-694	Twiglets	SN	1	393	12.3	11.8	63.3	0.6	12.4	1.6		800	45	2.9		0	0	0	78	0
12-547	Tzatziki	BN	1	76	3.4	5.5	3.4	3	0.3	3.58		369	75	0.22	22	66	0	0.1	7	1
12-468	Urad dahl, homemade	DR	1	81	4.8	3.2	8.7	0.8	2.7	0.44		334	31	1.2		26	0	0	38	0
18-487	Veal, escalope, fried in corn oil	MAI	1	196	33.7	6.8	0	0	0	1.76	0.07	86	6	0.9	8	6	1.3	4	17	0
18-486	Veal, escalope, raw	MAI	1	106	22.7	1.7	0	0	0	0.6		59	4	0.6	9	0	1.4	2	23	0
18-094	Veal, mince, raw	MAI	1	144	20.3	7	0	0		2.9		83	9	0.8	10	0	1.2	2	14	0
18-095	Veal, mince, stewed	MAI	1	205	26.3	11.1	0	0		4.7	0.12	74	16	1.1	8	0	1.5	3	15	0
15-656	Vegeburger, retail, grilled	DR	1	161	16.6	7.2	8	3.6	4.5			490	100	4.5					95	
15-657	Vegetable and cheese grill/burger, in crumbs, baked/grilled	DR	1	240	7	14	23	1.3		4.64	0.32	290	154	0.9	32	61		0.4	8	2
15-650	Vegetable bake, homemade	DR	1	121	4.3	5.9	13.7	4.6	1.2	2.65		107	109	0.41	15			0.4	9	4
15-344	Vegetable stir fry mix, fried in corn oil	DR	1	64	2	3.6	6.4	3.9		0.5		11	30	0.5			0	0	16	8
15-661	Vegetable stir fry mix, fried in rapeseed oil	DR	1	64	2	3.6	6.4	3.9		0.24		11	30	0.5			0	0	16	8
15-345	Vegetable stir fry mix, fried in sunflower oil	DR	1	64	2	3.6	6.4	3.9		0.4		11	30	0.5			0	0	16	8
15-621	Vegetables, mixed, cooked with onion, spice and tomatoes, homemade	DR	1	82	2.4	5.3	6.6	3.4	3.3	0.73		374	40	0.94		132	0	0	6	6
13-543	Vegetables, mixed, frozen, boiled in unsalted water	DG	1	42	3.3	0.5	6.6	3.6				15	35	0.8		420	0	0	52	13
13-604	Vegetables, mixed, stir-fry type, frozen, fried in rapeseed oil	DG	1	64	2	3.6	6.4	3.9				14	30	0.5			0	0	16	8
15-364	Vegetables, stir-fried, takeaway	DR	1	52	1.8	4.1	2.1	0.2	2.1	0.77	0.23	399	13	0.96		96	0	0	3	2
19-610	Venison in red wine and port, homemade	MR	1	88	9.7	2.5	3.4	1.6	0.6	1.46		186	12	1.7						0
18-390	Venison, meat only, raw	MEE	1	103	22.2	1.6	0	0		0.8		55	5	3.3						0
18-491	Venison, roast	MEE	1	165	35.6	2.5	0	0	0			52	6	5.1				1	6	0
17-239	Vermouth, dry	QG	1	109	0.1	0	3	3	0	0		11	7	0.3		0	0	0	0	0
15-823	Vine leaves, stuffed with rice	DR	1	263	2.6	17.8	23.8	10.5		2.55		551	126	1.07	4	70	0	0	7	4
17-339	Vinegar	WY	1	22	0.4	0	0.6	0.6	0	0		5	3	0.1		0	0	0	0	0
11-800	Wafers, plain ice cream wafers, not filled	AM	1	368	10.5	3	79.7	3.5	3.4	0.59	0.16	192	89	2.3	0	0	0	0	14	0
11-1130	Waffles, homemade	AP	1	335	9	15.3	43	3.4	1.9	8.96		306	150	1.25	34	190	0.7	1.1	12	1
14-879	Walnuts, kernel only	GA	1	688	14.7	68.5	3.3	2.6		7.47	7.47	7	94	2.9	9	0	0	0	66	0
14-887	Walnuts, kernel only, weighed with shells	GA	0.43	295	6.3	29.4	1.4	1.1		3.21		3	40	1.2	4	0	0	0	28	0
13-394	Water chestnuts, raw	DG	0.73	46	1.4	0.2	10.4	4.8				12	8	0.7		0	0	0		5
17-377	Water, distilled	WY	1	0	0	0	0	0	0	0		0	0	0	0	0	0	0	0	0
13-669	Watercress, raw	DG	1	10	1.9	0.3	0	0	1.5	0.09		37	138	0.72	7	265	0	0	43	62
11-1131	Welsh cakes, homemade	AN	1	432	5.5	17.8	61.9	31.5	1.7	10.8		238	81	1.16		222	0.5	0.4	6	0
11-1132	Welsh cheesecakes, homemade	AP	1	420	5.3	23.8	49.2	22.5	1.9	8.39		313	65	0.93				0.4	5	2
12-602	Welsh rarebit, homemade	BV	1	398	13.9	28.4	23.1	2.4	1.2	17.38		592	378	0.94	24	331	0.3	1.1	25	0
12-603	Welsh rarebit, wholemeal, homemade	BV	1	387	14.4	27.4	22.1	2.1	3.5	16.59		581	331	1.37		315	0.3	1	32	0
11-904	Wheat, bulgur, raw	AA	1	352	10.6	2	77.8	1.1	6.7	0.28	0.05	5	29	1.98	0	0	0	0	27	0
11-907	Wheatgerm	AA	1	352	27.3	8.4	44.7	16	13.9	1.13	0.51	3	45	8.08	0	0	0	0	277	0
16-268	Whelks, boiled	JM	1	89	19.5	1.2	0	0		0.2	0.21	280	84	3.3			0	21	6	0
16-269	Whelks, boiled, weighed with shells	JM	0.34	30	6.6	0.4	0	0		0.1		95	29	1.1			0	7	2	0
16-158	White fish, dried, salted	JA	0.75	148	34.5	1.1	0	0				7530	140	0.8				3	3	0
17-667	White sauce, savoury, made with semi-skimmed milk, homemade	WCD	1	131	4.4	8	11.1	5.1	0.3	5.04		100	137	0.16	35	100	0.1	0.9	5	1
17-778	White sauce, savoury, made with skimmed milk, homemade	WCD	1	118	4.5	6.5	11.1	5.2	0.3	4.03		102	142	0.17	35	80	0.1	0.9	6	1
17-779	White sauce, savoury, made with whole milk, homemade	WCD	1	158	4.4	10.8	11.6	4.9	0.3	6.8		105	136	0.18	36	128	0.1	0.9	5	1
17-841	White sauce, sweet, made with semi-skimmed milk, homemade	WCD	1	146	4	6.7	18.6	13.2	0.3	2.74		93	126	0.17				0.8	5	1
17-842	White sauce, sweet, made with skimmed milk, homemade	WCD	1	134	4.1	5.3	18.7	13.3	0.3	1.81		95	131	0.17				0.8	5	0
17-843	White sauce, sweet, made with whole milk, homemade	WCD	1	163	4	8.6	18.6	13.1	0.3	3.94		93	126	0.17				0.8	5	1
16-231	Whitebait, in flour, fried	JC	1	525	19.5	47.5	5.3	0.1				230	860	5.1						0
14-268	Whitecurrants, raw	FA	0.96	26	1.3	0	5.6	5.6		0		2	22	0.9		0	0	0		40
14-269	Whitecurrants, stewed with sugar	FA	1	57	1	0	14.2	14.2		0		1	17	0.7		0	0	0		23
14-270	Whitecurrants, stewed without sugar	FA	1	22	1.1	0	4.8	4.8		0		1	18	0.8		0	0	0		26
16-159	Whiting, flesh only, raw	JA	0.39	81	18.7	0.7	0	0		0.1		90	18	0.1	67	0	0			0
16-160	Whiting, flesh only, steamed	JA	1	92	20.9	0.9	0	0		0.1		110	21	0.1	80	0	0			0
16-161	Whiting, flesh only, steamed, weighed with bones and skin	JA	0.93	85	19.4	0.8	0	0		0.1		100	20	0.1	74	0	0			0
16-162	Whiting, in crumbs, fried in blended oil	JA	1	191	18.1	10.3	7	0.2		1.1		200	48	0.7		0	0			0
16-163	Whiting, in crumbs, fried in blended oil, weighed with bones and skin	JA	0.9	172	16.3	9.3	6.3	0.2		1		180	43	0.6		0	0			0
16-164	Whiting, in crumbs, fried in dripping	JA	1	191	18.1	10.3	7	0.2		5.7		200	48	0.7			0			0
16-165	Whiting, in crumbs, fried in dripping, weighed with bones and skin	JA	0.9	172	16.3	9.3	6.3	0.2		5.2		180	43	0.6			0			0
16-166	Whiting, in crumbs, fried in sunflower oil	JA	1	191	18.1	10.3	7	0.2		1.2		200	48	0.7		0	0			0
16-167	Whiting, in crumbs, fried in sunflower oil, weighed with bones and skin	JA	0.9	172	16.3	9.3	6.3	0.2		1.1		180	43	0.6		0	0			0
19-641	Wiener schnitzel, homemade	MR	1	213	21.2	8.5	13.4	0.7	0.2	1.15		117	27	1.03	14	13	1.5	1.6	25	0
17-812	Wine, mulled wine, homemade	QE	1	155	0.3	0.2	20.2	20.2	0.4	0.06		4	12	0.38		2	0	0	5	9
17-752	Wine, red	QE	1	76	0.1	0	0.2	0.2	0	0		7	7	0.9		0	0	0	1	0
17-754	Wine, rose, medium	QE	1	79	0.1	0	2.5	2.5	0	0		4	12	1		0	0	0	0	0
17-755	Wine, white, dry	QE	1	75	0.1	0	0.6	0.6	0	0		4	9	0.5		0	0	0	0	0
17-756	Wine, white, medium	QE	1	75	0.1	0	3	3	0	0		11	12	0.8		0	0	0	0	0
17-757	Wine, white, sparkling	QE	1	84	0.3	0	5.1	5.1	0	0		5	9	0.5		0	0	0	0	0
17-233	Wine, white, sweet	QE	1	94	0.2	0	5.9	5.9	0	0		13	14	0.6		0	0	0	0	0
16-270	Winkles, boiled	JM	1	72	15.4	1.2	0	0		0.2	0.23	750	130	10.2	80		0	36		0
16-271	Winkles, boiled, weighed with shells	JM	0.19	14	2.9	0.2	0	0		0		140	25	1.9	15		0	7		0
17-723	Worcestershire sauce	WCN	1	113	1.4	0.1	28.3	21.5	0	0		1500	190	10.1	1	1	0	0	1	0
13-398	Yam, baked	DG	1	153	2.1	0.4	37.5	0.9		0.1		3	20	0.9		0	0	0	7	5
13-655	Yam, flesh only, boiled in unsalted water	DG	1	118	1.6	0.2	29.3	1.9	2.3	0.07		0	3	0.34	1	0	0	0	6	4
13-397	Yam, flesh only, raw	DG	0.81	114	1.5	0.3	28.2	0.7		0.1		2	15	0.7		0	0	0	8	4
13-401	Yam, steamed	DG	1	114	1.5	0.3	28.2	0.7		0.1		1	13	0.7		0	0	0	6	4
17-517	Yeast extract	WY	1	180	40.7	0.4	3.5	1.6	0			4300	70	2.9	49	0	0	14.5	2620	0
17-378	Yeast, bakers, compressed	WY	1	53	11.4	0.4	1.1	0				16	25	5		0	0	0	1250	0
17-379	Yeast, dried	WY	1	169	35.6	1.5	3.5	0				50	80	20		0	0	0	4000	0
12-377	Yogurt, Greek style, fruit	BN	1	137	4.8	8.4	11.2	10.5	0	5.57		64	141	0.16	39	115	0.1	0	6	0
12-555	Yogurt, Greek style, plain	BN	1	133	5.7	10.2	4.8	4.5	0	6.75	0.05	66	126	0.11	39	115	0.1	0.2	18	0
12-380	Yogurt, low fat, fruit	BN	1	78	4.2	1.1	13.7	12.7	0.3	0.8		62	140	0.11	48	10	0	0.3	16	1
12-904	Yogurt, low fat, hazelnut	BNH	1	91	4.4	1.5	16	14.9	0.9	0.58	0.01	58	160	0.17	46	8	0.1	0.3	18	1
12-379	Yogurt, low fat, plain	BN	1	57	4.8	1	7.8	7.5		0.66	0	63	162	0.08	34	8	0.1	0.3	18	1
12-905	Yogurt, low fat, toffee	BNH	1	91	3.8	0.9	18	16.8	0	0.62	0.01	67	159	0.11	34	8	0.1	0.3	18	1
12-609	Yogurt, soya, non-dairy alternative to yogurt, fruit, fortified	BN	1	72	3.3	2	11	10.7	1	0.32	0.15	24	120	0.45			0.8	0.4		
12-532	Yogurt, virtually fat free/diet, fruit	BN	1	59	4.8	0.2	10.1	9.4	0.4	0.1		62	140	0.1		0	0	0.3	8	1
12-533	Yogurt, virtually fat free/diet, plain	BN	1	54	5.4	0.2	8.2	7.9	0	0.1		71	160	0.13	53	0	0	0.3	18	1
12-375	Yogurt, whole milk, fruit	BN	1	109	4	3	17.7	16.6		2.01	0.02	58	122	0.12	27	36	0.1	0.3	10	1
12-530	Yogurt, whole milk, infant, fruit flavour	BN	1	90	3.8	3.7	11.1	10.4	0.2	2.45	0.02	46	120	0.21	27	36	0.1	0.3	10	0
12-184	Yogurt, whole milk, plain	BNE	1	79	5.7	3	7.8	7.8	0	1.91	0.02	80	200	0.1	63	32	0	0.2	18	1
12-515	Yogurt, whole milk, twin pot, not fruit	BN	1	148	4.2	5.6	21.5	18.2	0.3	3.2		100	136							
12-531	Yogurt, whole milk, twin pot, thick and creamy with fruit	BN	1	106	4.1	3.2	16.2	15.6	1			53	130	0.16		23	0	0.2	13	2
11-960	Yorkshire pudding, made with semi-skimmed milk, homemade	AT	1	197	6.7	8.3	25.6	3.5	1.1	1.89		52	119	0.8	29	31	0.4	1	9	2
11-1135	Yorkshire pudding, made with skimmed milk, homemade	AT	1	190	6.8	7.4	25.9	3.6	1.1	1.23		54	123	0.8	28	18	0.4	1	9	1
11-1146	Yorkshire pudding, made with whole milk	AT	1	211	6.7	9.8	25.8	3.4	1.1	2.78		52	119	0.8	29	45	0.4	1	14	1
"""#
}
