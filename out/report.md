# BIS Policy Rate Monitor — Report

_Generated 2026-06-04T00:38:21Z · snapshot as of **2026-06-04** · window from **2015-01-01**._

## Latest snapshot

| Area | Name | Latest rate (%) | Last change | Δ vs prev | Unit | Decimals | Source |
|------|------|----------------:|-------------|----------:|------|---------:|--------|
| US | United States | 3.625 | 2025-12-11 | -0.25 | Per cent per year | Four | US Federal Reserve System |
| XM | Euro area | 2 | 2025-06-11 | -0.25 | Per cent per year | Four | European Central Bank |
| GB | United Kingdom | 3.75 | 2025-12-18 | -0.25 | Per cent per year | Four | Bank of England |
| JP | Japan | 0.75 | 2025-12-22 | +0.25 | Per cent per year | Four | Bank of Japan |
| CH | Switzerland | 0 | 2025-06-20 | -0.25 | Per cent per year | Four | Swiss National Bank |

## Chart

![Policy rates step chart](policy_rates.png)

_Step chart: policy rates are forward-filled (a rate holds until it changes), so the lines
step rather than slope. Euro area is 'XM' (not EA/EU) in the BIS codelist._

## Series definitions & notes

**US — United States**  
_Central bank policy rates - United States - Monthly - End of period_  
Source: US Federal Reserve System  
Definition: From 19 Dec 1985 onwards: mid-point of the Federal Reserve target rate; from 1 Jul 1954 to 18 Dec 1985: US Fed Funds effective rate.  

**XM — Euro area**  
_Central bank policy rates - Euro area - Monthly - End of period_  
Source: European Central Bank  
Definition: From 18 Sep 2024 onwards: official central bank steering rate is the deposit facility rate, fixed rate; from 15 Oct 2008 to 17 Sep 2024: official central bank liquidity providing, main refinancing operations, fixed rate; from 28 Jun 2000 to 14 Oct 2008: official central bank liquidity providing, main refinancing operations, minimum bid rate; from 5 Jan 1999 to 27 Jun 2000: official central bank liquidity providing, main refinancing operations, fixed rate.  

**GB — United Kingdom**  
_Central bank policy rates - United Kingdom - Daily - End of period_  
Source: Bank of England  
Definition: From 3 Aug 2006 onwards: official bank rate; from 6 May 1997 to 2 Aug 2006: repo rate; from 20 Aug 1981 to 5 May 1997: minimum Bank of England Band 1 dealing rate; from 16 Oct 1972 to 19 Aug 1981: minimum lending rate; from 1 Jan 1946 to 15 Oct 1972: bank rate.  

**JP — Japan**  
_Central bank policy rates - Japan - Daily - End of period_  
Source: Bank of Japan  
Definition: From 22 Dec 2025 onwards: the BOJ encourages the uncollateralized overnight call rate to remain at around 0.75 percent; From 27 Jan 2025 to 21 Dec 2025: the BOJ encourages the uncollateralized overnight call rate to remain at around 0.50 percent; From 1 Aug 2024 to 26 Jan 2025: the BOJ encouraged the UOCR to remain at around 0.25% ; From 21 Mar 2024 to 31 July: the BOJ encouraged the UOCR to remain at around 0 to 0.1 %; from 21 Sep 2016 to 20 Mar 2024: the BOJ set the guideline for market operations which specifies a short-term policy interest rate at minus 0.1% and a target level of 10-year JGB yields at around 0%. Short-term policy interest rate; from 4 Apr 2013 to 20 Sep 2016: no policy rate; from 5 Oct 2010 to 3 Apr 2013: the BOJ encouraged the UOCR to remain at around 0 to 0.1%; from 19 Dec 2008 to 4 Oct 2010: the BOJ encouraged the UOCR to remain at around 0. %; from 31 Oct 2008 to 18 Dec 2008: the BOJ encouraged the UOCR to remain at around 0.3%; from 21 Feb 2007 to 30 Oct 2008: the BOJ encouraged the UOCR to remain at around 0.5%; before 21 Feb 2007, refer to https://data.bis.org/topics/CBPOL  

**CH — Switzerland**  
_Central bank policy rates - Switzerland - Daily - End of period_  
Source: Swiss National Bank  
Definition: From 13 June 2019 onwards SNB Policy rate; From 1 Jan 2000 to 12 June 2019 mid-point of the SNB target range; from 1 Jan 1946 to 31 Dec 1999: discount rate.  

## Provenance

- **Source:** https://data.bis.org/static/bulk/WS_CBPOL_csv_flat.zip
- **Downloaded:** 2026-06-04T00:35:22Z
- **Zip size:** 4077523 bytes
- **Zip SHA-256:** `03b8a1ffbf08411ac5869869dd012e009ba4b1c0192365d1e3136e0dc81a1852`

Data: BIS Data Portal — _Central bank policy rates_ (topic CBPOL). Built by `policy-rate-monitor.sh` (Bash).
