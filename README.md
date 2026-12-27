# Zippto Night Owl – Data Analyst Project

## Project Overview

Zippto is a 10-minute grocery delivery platform operating across four Indian cities. This project analyzes its midnight delivery operations (12 AM–4 AM IST) to evaluate business performance, unit economics, customer behavior, and the impact of a free-delivery experiment.

The analysis covers 16 weeks of operational data from 3 August 2026 to 22 November 2026.

**Objective:** Determine whether Zippto should expand its night-delivery operations and offer free delivery to night customers.

## Live Dashboard

**Streamlit Dashboard:**  
https://zippto-night-owl-1.streamlit.app/

The interactive dashboard provides:

- Total orders and GMV
- Average Order Value (AOV)
- Contribution margin per order
- Customer repeat rate
- On-time delivery percentage
- City, hour-band, week, and experiment-group filters
- Order-level drill-down and CSV export

## Dataset

The project includes the following source files:

| File                      | Description                                         |
| ------------------------- | --------------------------------------------------- |
| orders.csv                | Order-level transaction data                        |
| customers.csv             | Customer information                                |
| stores.csv                | Store information and night-enabled status          |
| riders.csv                | Rider and city information                          |
| experiment_assignment.csv | Free-delivery experiment assignments                |
| cost_rider_by_hour.csv    | Hourly rider cost per order                         |
| cost_sheet.json           | Gross margin, packaging, and store-cost assumptions |

## Analysis Methodology

### M1 – Data Quality

Identified and addressed:

- Duplicate order IDs and duplicate rows
- Inconsistent city spellings
- Mixed UTC and IST timestamps
- Refund transactions represented as negative rows
- Test orders
- Delivered-order filtering

The cleaned analysis uses delivered orders, corrected city names, IST timestamps, and separately linked refunds.

### M2 – Unit Economics

Contribution margin was calculated using:

**Net Revenue = 22% × (GMV − Discount) + Delivery Fee**

**Contribution = Net Revenue − Rider Cost − Packaging Cost − Night Store Cost Allocation**

Cost assumptions:

- Gross margin on goods: 22%
- Packaging: ₹7 per order
- Night store cost: ₹2,300 per night-enabled store per night
- Rider costs: based on hourly cost data

Store-night costs include applicable store-nights even when a store has zero orders.

### M3 – Business Questions

Answered all 12 assigned business questions covering:

- Delivered orders
- Net GMV by city
- Night order share
- Day versus night AOV
- On-time delivery
- Contribution margin
- City-level profitability
- Night repeat rate
- Refund rate
- Duplicate records
- UTC timestamps
- Free-delivery experiment frequency

### M4 – Experiment Analysis

Compared free-delivery and control groups.

Evaluation included:

- Randomisation balance checks
- Conversion rate
- Orders per assigned user
- Average Order Value
- Contribution margin
- Statistical significance and confidence intervals
- Weekly treatment-effect trends to investigate a possible novelty effect

The analysis uses an intention-to-treat approach, retaining all assigned users in the relevant group denominators.

### M5 – Interactive Dashboard

Developed using Streamlit and Plotly.

Features include:

- Business KPI cards
- Interactive charts
- Multiple filters
- Order-level search
- CSV download

### M6 – CFO Memo

A one-page CFO memo summarizes the business decision, supporting evidence, recommendations, and risks.

### M7 – AI Judgment

The final submission documents where AI assisted the analysis, how outputs were verified, and an actual example of an AI error or limitation.

## Key Findings

| Metric                   |         Result |
| ------------------------ | -------------: |
| Cleaned delivered orders |        316,981 |
| Net GMV since launch     | ₹95,105,024.41 |
| Night contribution/order |        -₹21.52 |
| Day contribution/order   |         ₹97.17 |
| Night AOV                |        ₹475.08 |
| Day AOV                  |        ₹575.30 |
| Night repeat rate        |         85.72% |
| Night refund GMV rate    |          2.72% |
| Day refund GMV rate      |          1.81% |

### Free-Delivery Experiment

| Metric                                    |                   Result |
| ----------------------------------------- | -----------------------: |
| Night order frequency lift                |                  +14.85% |
| Conversion rate difference                | +0.353 percentage points |
| AOV difference                            |                   +₹0.99 |
| Contribution per assigned user difference |                  -₹19.17 |

The frequency increase was statistically significant, while conversion and AOV differences were not statistically significant.

The treatment group's contribution per assigned user was significantly lower.

## Business Recommendation

Do not introduce blanket free delivery for all night orders.

Although free delivery increased order frequency, the improvement did not translate into better contribution economics.

Further experiments should investigate targeted offers, minimum order values, and city-level profitability.

## Project Structure

```text
Zippto-Night-Owl-Data-Analysis/
│
├── README.md
├── requirements.txt
│
├── dashboard/
│   ├── app.py
│   ├── dashboard_data.csv
│   ├── dashboard_data.parquet
│   └── requirements.txt
│
├── datasets/
│   ├── cost_rider_by_hour.csv
│   ├── cost_sheet.json
│   ├── customers.csv
│   ├── experiment_assignment.csv
│   ├── orders.csv
│   ├── orders_cleaned.csv
│   ├── questions.md
│   ├── README.md
│   ├── riders.csv
│   └── stores.csv
│
├── notebooks/
│   ├── 01_data_exploration.ipynb
│   ├── 02_data_cleaning.ipynb
│   └── 03_business_analysis.ipynb
│
├── reports/
│   ├── cfo_memo.pdf
│   ├── M7_AI_Judgment.md
│   └── zippto_analysis_report.pdf
│
├── sql/
│   ├── business_questions.sql
│   └── cleaning.sql
│
└── visuals/
    ├── 01_dashboard_overview.png
    ├── 02_orders_by_hour_band.png
    ├── 03_city_analysis.png
    ├── 04_experiment_analysis.png
    └── 05_order_drilldown.png
```

## Technologies Used

- Python
- Pandas
- NumPy
- Matplotlib
- Seaborn
- SciPy
- Statsmodels
- SQL
- Streamlit
- Plotly
- Jupyter Notebook
- Git and GitHub

## Running the Dashboard Locally

Clone the repository:

```bash
git clone https://github.com/Shubh50575/Zippto-Night-Owl-Data-Analysis.git
cd Zippto-Night-Owl-Data-Analysis
```

Install dashboard dependencies:

```bash
pip install -r dashboard/requirements.txt
```

Run the application:

```bash
streamlit run dashboard/app.py
```

## Conclusion

The project combines data cleaning, business analytics, experimentation, unit economics, and interactive visualization to evaluate the profitability and scalability of night-time grocery delivery operations.