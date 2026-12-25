
import streamlit as st
import pandas as pd
import plotly.express as px
import numpy as np
from pathlib import Path

# --------------------------------
# PAGE CONFIGURATION
# --------------------------------

st.set_page_config(
    page_title="Zippto Night Owl Analytics",
    page_icon="🌙",
    layout="wide"
)

# --------------------------------
# LOAD DATA
# --------------------------------

BASE_DIR = Path(__file__).resolve().parent
DATA_PATH = BASE_DIR / "dashboard_data.parquet"

@st.cache_data
def load_data():
    df = pd.read_parquet(DATA_PATH)
    df['created_at_ist'] = pd.to_datetime(df['created_at_ist'])
    return df

df = load_data()

# --------------------------------
# DASHBOARD TITLE
# --------------------------------

st.title("🌙 Zippto Night Owl Analytics")
st.markdown(
    "### Business Performance & Experiment Dashboard"
)

st.caption(
    "Analysis period: August–November 2026 | "
    "Timezone: IST"
)

st.divider()

# --------------------------------
# SIDEBAR FILTERS
# --------------------------------

st.sidebar.header("Dashboard Filters")

city_options = ['All'] + sorted(df['city'].dropna().unique().tolist())

hour_options = [
    'All',
    'Night',
    'Early Morning',
    'Morning',
    'Afternoon',
    'Evening',
    'Late Night'
]

week_options = ['All'] + sorted(df['week'].dropna().unique().tolist())

experiment_options = (
    ['All'] +
    sorted(df['experiment_group'].dropna().unique().tolist())
)

selected_city = st.sidebar.selectbox(
    "Select City", city_options
)

selected_hour = st.sidebar.selectbox(
    "Select Hour Band", hour_options
)

selected_week = st.sidebar.selectbox(
    "Select Week", week_options
)

selected_experiment = st.sidebar.selectbox(
    "Select Experiment Group", experiment_options
)

# --------------------------------
# APPLY FILTERS
# --------------------------------

filtered = df.copy()

if selected_city != 'All':
    filtered = filtered[filtered['city'] == selected_city]

if selected_hour != 'All':
    filtered = filtered[filtered['hour_band'] == selected_hour]

if selected_week != 'All':
    filtered = filtered[filtered['week'] == selected_week]

if selected_experiment != 'All':
    filtered = filtered[
        filtered['experiment_group'] == selected_experiment
    ]

# --------------------------------
# KPI CALCULATIONS
# --------------------------------

total_orders = filtered['order_id'].nunique()

total_gmv = filtered['gmv'].sum()

aov = (
    total_gmv / total_orders
    if total_orders > 0 else 0
)

margin_per_order = (
    filtered['contribution_margin'].sum() / total_orders
    if total_orders > 0 else 0
)

customer_orders = (
    filtered.groupby('customer_id')['order_id'].nunique()
)

total_customers = len(customer_orders)

repeat_customers = (customer_orders >= 2).sum()

repeat_rate = (
    repeat_customers / total_customers * 100
    if total_customers > 0 else 0
)

on_time_orders = (
    filtered['delivered_minutes'] <= filtered['promised_minutes']
).sum()

on_time_percentage = (
    on_time_orders / total_orders * 100
    if total_orders > 0 else 0
)

# --------------------------------
# DISPLAY SIX KPI CARDS
# --------------------------------

st.subheader("📊 Key Performance Indicators")

col1, col2, col3 = st.columns(3)

col1.metric("Total Orders", f"{total_orders:,}")

col2.metric("Total GMV", f"₹{total_gmv:,.2f}")

col3.metric("Average Order Value", f"₹{aov:,.2f}")

col4, col5, col6 = st.columns(3)

col4.metric(
    "Contribution Margin / Order",
    f"₹{margin_per_order:,.2f}"
)

col5.metric("Repeat Rate", f"{repeat_rate:.2f}%")

col6.metric("On-Time Delivery", f"{on_time_percentage:.2f}%")

st.divider()

st.info(f"Showing {total_orders:,} orders based on selected filters.")


# --------------------------------
# INTERACTIVE CHARTS
# --------------------------------

st.header("📈 Business Performance Analysis")

if filtered.empty:

    st.warning("No data available for selected filters.")

else:

    # 1. Orders by Hour Band
    st.subheader("1. Orders by Hour Band")

    hourly_orders = (
        filtered.groupby('hour_band', observed=True)['order_id']
        .nunique()
        .reset_index(name='total_orders')
    )

    fig1 = px.bar(
        hourly_orders,
        x='hour_band',
        y='total_orders',
        title="Order Distribution Across Hour Bands",
        text_auto=True
    )

    st.plotly_chart(fig1, use_container_width=True)

    # 2. GMV by City
    st.subheader("2. GMV by City")

    city_gmv = (
        filtered.groupby('city', observed=True)['gmv']
        .sum()
        .reset_index()
    )

    fig2 = px.bar(
        city_gmv,
        x='city',
        y='gmv',
        title="GMV Contribution by City",
        text_auto='.2s'
    )

    st.plotly_chart(fig2, use_container_width=True)

    # 3. Weekly Order Trend
    st.subheader("3. Weekly Order Trend")

    weekly_orders = (
        filtered.groupby('week', observed=True)['order_id']
        .nunique()
        .reset_index(name='total_orders')
        .sort_values('week')
    )

    fig3 = px.line(
        weekly_orders,
        x='week',
        y='total_orders',
        markers=True,
        title="Weekly Order Trend"
    )

    st.plotly_chart(fig3, use_container_width=True)

    # 4. Contribution Margin by Hour Band
    st.subheader("4. Contribution Margin by Hour Band")

    hourly_margin = (
        filtered.groupby('hour_band', observed=True)
        .agg(
            total_orders=('order_id', 'nunique'),
            total_margin=('contribution_margin', 'sum')
        )
        .reset_index()
    )

    hourly_margin['margin_per_order'] = (
        hourly_margin['total_margin'] /
        hourly_margin['total_orders']
    )

    fig4 = px.bar(
        hourly_margin,
        x='hour_band',
        y='margin_per_order',
        title="Contribution Margin per Order",
        text_auto='.2f'
    )

    fig4.add_hline(y=0, line_dash="dash")

    st.plotly_chart(fig4, use_container_width=True)

    # 5. Experiment Performance
    st.subheader("5. Experiment Group Performance")

    experiment_performance = (
        filtered[
            filtered['experiment_group'].isin(
                ['control', 'free_delivery']
            )
        ]
        .groupby('experiment_group', observed=True)
        .agg(
            total_orders=('order_id', 'nunique'),
            total_margin=('contribution_margin', 'sum')
        )
        .reset_index()
    )

    experiment_performance['margin_per_order'] = (
        experiment_performance['total_margin'] /
        experiment_performance['total_orders']
    )

    fig5 = px.bar(
        experiment_performance,
        x='experiment_group',
        y='margin_per_order',
        title="Experiment: Margin per Order",
        text_auto='.2f'
    )

    fig5.add_hline(y=0, line_dash="dash")

    st.plotly_chart(fig5, use_container_width=True)



# --------------------------------
# ORDER LEVEL DRILL-DOWN
# --------------------------------

st.divider()

st.header("🔎 Order-Level Drill-Down")

st.write(
    "Explore individual orders based on the selected dashboard filters."
)

search_id = st.text_input(
    "Search by Order ID or Customer ID",
    placeholder="Enter Order ID or Customer ID"
)

drilldown_data = filtered.copy()

if search_id:
    drilldown_data = drilldown_data[
        drilldown_data['order_id'].str.contains(
            search_id, case=False, na=False
        ) |
        drilldown_data['customer_id'].str.contains(
            search_id, case=False, na=False
        )
    ]

st.write(f"Matching Orders: {len(drilldown_data):,}")

display_columns = [
    'order_id',
    'customer_id',
    'city',
    'created_at_ist',
    'hour_band',
    'gmv',
    'discount',
    'delivery_fee',
    'experiment_group',
    'contribution_margin'
]

st.dataframe(
    drilldown_data[display_columns],
    use_container_width=True,
    hide_index=True
)

csv_data = drilldown_data[display_columns].to_csv(index=False)

st.download_button(
    label="Download Filtered Orders CSV",
    data=csv_data,
    file_name="zippto_filtered_orders.csv",
    mime="text/csv"
)

