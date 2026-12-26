# M7 — AI Judgment
## Zippto Night Owl | Data Analyst Build

### 1. Where AI helped

AI was used as an analytical assistant during the project, not as the source of truth.

- **Analysis planning:** helped break the brief into data-quality checks, unit-economics calculations, the 12 business questions, experiment analysis, dashboard requirements, and the CFO recommendation.
- **SQL development:** helped draft and review SQL for timestamp normalization, city standardization, duplicate audits, refund attribution, hourly rider costs, and contribution calculations.
- **Interpretation and communication:** helped turn calculated metrics into concise business explanations and structure the report and CFO memo.
- **Debugging:** helped identify SQL logic and syntax problems during review.

### 2. How AI output was checked

AI-generated code and explanations were treated as hypotheses and checked against the supplied data and project logic.

1. **Data-quality reconciliation:** compared raw row counts, distinct order IDs, duplicate counts, test-order counts, timestamp formats, and city values before and after cleaning.
2. **Independent calculation:** reproduced key business metrics from the supplied CSV/JSON data with Python rather than treating generated SQL output as proof.
3. **Formula review:** checked the contribution build-up explicitly:
   `net revenue = GMV - discounts`; then subtract rider cost, packaging cost, and the applicable store-night cost.
4. **Join and denominator checks:** checked refund-to-original-order mapping, experiment assignment joins, and the user denominators used for experiment rates.
5. **Uncertainty checks:** kept descriptive differences separate from statistically significant effects. A positive frequency difference alone is not proof that free delivery caused a profitable outcome.

**Execution limitation:** the available analysis environment did not have a MySQL server/client. The SQL was reviewed and corrected, but it was not executed by MySQL in that environment. Data results independently reproduced in Python must not be described as MySQL execution results.

### 3. One specific place AI was wrong

An early SQL draft handled duplicates using a row-level exact-match rule. That was insufficient for this dataset: some repeated `order_id` records differed in raw city spelling or timestamp representation, so they were not exact row matches before normalization. The first draft could therefore leave duplicate business orders in the analysis.

A separate join issue was also found in the refund logic: refund order IDs use an `-R` suffix, so joining the refund ID directly to the delivered order ID would fail to attribute those refunds to their original orders.

**Correction:** normalize the relevant fields before deduplication and map each refund ID back to its original order by removing the documented `-R` suffix. Then reconcile the resulting counts and refund totals against the raw files. The corrected logic still needs to be run in the target MySQL version before claiming SQL execution is verified.

### 4. What I learned

AI can accelerate drafting, debugging, and explanation, but it can produce plausible code with incorrect join keys, duplicate logic, assumptions, or denominators. I remain responsible for checking the data, formulas, joins, statistical interpretation, and final business recommendation.

### Walkthrough-ready answer

**Where did AI help?** It helped structure the analysis, draft and review SQL, debug logic, and communicate findings.

**How did you check it?** I reconciled row counts and keys, independently reproduced key metrics from the source files using Python, and reviewed the business formulas and experiment denominators.

**Where was it wrong?** The first duplicate-removal logic only removed exact duplicate rows and could miss repeated order IDs whose raw city or timestamp representation differed. The refund join also needed the `-R` suffix handled. I corrected these issues and documented that the SQL still requires execution in MySQL for final runtime verification.
