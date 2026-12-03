//------------------------------------------------------------------------------
* LCF lower-tail Pareto: eyeball tests (2023), coefficient tables and coef plots
*
* Run after create_LCF_consumption.do. Sample: interview years 2011-2023, reference
* person aged 19-79 and nonzero food spending (as in pareto_LCF.R), cons_annual >= 1000
* and nonzero spending on the category (as in create_LCF_pareto.do).
* Estimator of create_LCF_pareto.do: weighted reg of ln(CDF) on ln(x) over percentiles <= 5 or <= 10
* (unweighted percentiles, as xtile does).
*
* Two aggregations x two thresholds. Produces ONLY:
*   $FIG/eyeball_LCF_<agg>_<category>_2023.png   one per category in each aggregation
*   $FIG/coefplot_LCF_<agg>_p<05|10>.png         one per aggregation-threshold combo
*   $TAB/pareto_LCF_<agg>_p<05|10>.tex           one per aggregation-threshold combo
//------------------------------------------------------------------------------

args root                   // optional: do create_LCF_eyeball_tables.do "C:/other/root"
clear all
set more off
set sortseed 20231109       // cumul splits ties by sort order: make that reproducible

** dirs

global ROOT = "C:/Users/G1SAM03/FRBC Dropbox/Sam Moore/Nico/LCF_pareto"
if `"`root'"' != "" global ROOT = `"`root'"'
global CLEAN = "$ROOT/clean"
global FIG   = "$ROOT/figures"
global TAB   = "$ROOT/tables"
cap mkdir "$FIG"
cap mkdir "$TAB"

** switches

numlist "2011/2023"
local years `r(numlist)'
local eye_year = 2023
local data   "LCF"
local place  "England"
local cur    "GBP"

** aggregations

local vars_base c_food c_alctob c_clothing c_housing c_furnish c_health c_transport ///
                c_comms c_recreation c_education c_resthotel c_misc cons_annual
local vars_agg  cons_food cons_housing cons_other cons_total

local l_c_food       "Food & non-alcoholic drinks"
local l_c_alctob     "Alcohol & tobacco"
local l_c_clothing   "Clothing & footwear"
local l_c_housing    "Housing, fuel & power"
local l_c_furnish    "Furnishings & hh equipment"
local l_c_health     "Health"
local l_c_transport  "Transport"
local l_c_comms      "Communication"
local l_c_recreation "Recreation & culture"
local l_c_education  "Education"
local l_c_resthotel  "Restaurants & hotels"
local l_c_misc       "Misc goods & services"
local l_cons_annual  "Total consumption"
local l_cons_food    "Food & non-alcoholic drinks"
local l_cons_housing "Housing, fuel & power"
local l_cons_other   "All other goods & services"
local l_cons_total   "Total consumption"

local aggname_base "12 divisions and total"
local aggname_agg  "food, housing, other and total"

//------------------------------------------------------------------------------
** Data
//------------------------------------------------------------------------------

use "$CLEAN/LCF_consumption_2011_2024.dta", clear
keep if inrange(int_year, 2011, 2023)

** sample selection of pareto_LCF.R: reference person aged 19-79 (p396p is top-coded
** at 80 = "80 or older") and nonzero food spending
keep if inrange(p396p, 19, 79)
drop if c_food == 0 | missing(c_food)
tab int_year

** outliers
drop if cons_annual < 1000

gen double cons_food    = c_food
gen double cons_housing = c_housing
egen double cons_other  = rowtotal(c_alctob c_clothing c_furnish c_health c_transport ///
    c_comms c_recreation c_education c_resthotel c_misc), missing
gen double cons_total   = cons_annual

gen int    year = int_year
gen double wt   = wt_annual
gen byte   imp  = 1
keep hhid year imp wt `vars_base' `vars_agg'
sort hhid
tempfile clean coefs
save `clean'

//------------------------------------------------------------------------------
** Coefficients for all years, eyeball tests for `eye_year'
//------------------------------------------------------------------------------

tempname post
postfile `post' str4 agg str20 var int pos int year int imp int thr double coef using `coefs'

levelsof imp, local(imps)
local imp1 : word 1 of `imps'

foreach agg in base agg {
    local pos = 0
    foreach var of local vars_`agg' {
        local ++pos
        foreach year of local years {
            foreach imp of local imps {

                use hhid year imp wt `var' if year == `year' & imp == `imp' & `var' != 0 ///
                    & !missing(`var') using `clean', clear
                if _N == 0 {
                    di as error "no observations: `var' `year' `imp'"
                    continue
                }

                cumul `var' [aw = wt], gen(cdf)
                gen double ln_x   = ln(`var')
                gen double ln_cdf = ln(cdf)

                * upper bounds of the bottom 5 and 10 percent (same cut-offs as xtile, n(100))
                _pctile `var', p(5 10)
                * tail flags straight from r(): a local would round the cut-off and can drop
                * households tied at it. c5 and c10 only position the vertical lines
                gen byte tail5  = `var' <= r(r1)
                gen byte tail10 = `var' <= r(r2)
                local c5  = r(r1)
                local c10 = r(r2)

                foreach t in 5 10 {
                    local a`t' = .
                    local b`t' = .
                    cap reg ln_cdf ln_x [aw = wt] if tail`t'
                    if _rc == 0 {
                        if _b[ln_x] > 0 {
                            local a`t' = _b[_cons]
                            local b`t' = _b[ln_x]
                        }
                    }
                    post `post' ("`agg'") ("`var'") (`pos') (`year') (`imp') (`t') (`b`t'')
                }

                if `year' != `eye_year' | `imp' != `imp1' continue
                if missing(`b5', `b10') {
                    di as error "no eyeball test for `var': slope not estimated"
                    continue
                }

                * ---- eyeball test: whole distribution (left), bottom 10% (right) ----
                qui keep if `var' > 0
                foreach panel in whole bottom {

                    local cond ""
                    local ttl "Whole distribution"
                    if "`panel'" == "bottom" {
                        local cond "if tail10"
                        local ttl "Bottom 10%"
                    }
                    qui sum `var' `cond'
                    local xlo  = r(min)
                    local xend = r(max)
                    if "`panel'" == "bottom" local xend = `xend'*1.1
                    qui sum cdf `cond'
                    local ylo = r(min)
                    local yhi = r(max)

                    * log-axis labels: 1-2-5 steps if the range is short, else powers of 10
                    local xl ""
                    local steps "1"
                    if log10(`xend'/`xlo') < 2 local steps "1 2 5"
                    forval e = -2/7 {
                        foreach m of local steps {
                            local v = `m'*10^`e'
                            if inrange(`v', `xlo', `xend') {
                                local f : display %12.0gc `v'
                                local f = trim("`f'")
                                local xl `"`xl' `v' "`f'""'
                            }
                        }
                    }
                    local yl ""
                    foreach v in .00001 .0001 .001 .01 .02 .05 .1 1 {
                        if inlist(`v', .02, .05) & "`panel'" == "whole" continue
                        if inrange(`v', `ylo', `yhi'*1.01) local yl "`yl' `v'"
                    }

                    * fitted lines: straight in log-log, so two end points are enough
                    foreach t in 5 10 {
                        local fxl = max(`xlo',  exp((ln(`ylo') - `a`t'')/`b`t''))
                        local fxr = min(`xend', exp((ln(`yhi') - `a`t'')/`b`t''))
                        local fyl = exp(`a`t'' + `b`t''*ln(`fxl'))
                        local fyr = exp(`a`t'' + `b`t''*ln(`fxr'))
                        local fit`t' "`fyl' `fxl' `fyr' `fxr'"
                        local s`t' : display %5.2f `b`t''
                        local s`t' = trim("`s`t''")
                    }

                    twoway (scatter cdf `var' `cond', msymbol(Oh) msize(vsmall) mcolor(gs9))   ///
                        (pci `ylo' `c5'  `yhi' `c5',  lcolor("42 120 214") lpattern(shortdash) lwidth(medthick)) ///
                        (pci `ylo' `c10' `yhi' `c10', lcolor("235 104 52") lpattern(dash) lwidth(medthick)) ///
                        (pci `fit5',  lcolor("42 120 214") lpattern(solid) lwidth(medthick))   ///
                        (pci `fit10', lcolor("235 104 52") lpattern(solid) lwidth(medthick)),  ///
                        xscale(log range(`xlo' `xend')) yscale(log)                            ///
                        xlabel(`xl', labsize(small)) ylabel(`yl', angle(0) labsize(small) glcolor(gs15)) ///
                        xtitle("`cur' per year (log scale)") ytitle("Empirical CDF (log scale)") ///
                        title("`ttl'", size(medium) color(black))                              ///
                        legend(order(2 "5th percentile" 3 "10th percentile"                    ///
                            4 "Fit, bottom 5% (slope `s5')" 5 "Fit, bottom 10% (slope `s10')") ///
                            rows(2) size(small) position(6) region(lstyle(none)))              ///
                        graphregion(color(white)) plotregion(color(white)) name(g_`panel', replace) nodraw
                }
                graph combine g_whole g_bottom, rows(1) xsize(11) ysize(5) graphregion(color(white)) ///
                    title("`l_`var'', `place', `eye_year'", size(medium) color(black))
                graph export "$FIG/eyeball_`data'_`agg'_`var'_`eye_year'.png", replace width(2600)
                graph drop _all
            }
        }
    }
}
postclose `post'

//------------------------------------------------------------------------------
** One table and one coef plot per aggregation-threshold combo
//------------------------------------------------------------------------------

use `coefs', clear
collapse (mean) coef, by(agg var pos year thr)   // averages over implicates, if any
local ny : word count `years'

* vertical offset by year inside each category, so dots do not hide each other
gen double ypos = pos
local n = 0
foreach year of local years {
    local ++n
    replace ypos = pos + 0.6*((`n' - 1)/(`ny' - 1) - 0.5) if year == `year'
}

foreach agg in base agg {
    local nv : word count `vars_`agg''

    foreach t in 5 10 {
        local tt : display %02.0f `t'

        * ---- table: categories in rows, years in columns ----
        file open tab using "$TAB/pareto_`data'_`agg'_p`tt'.tex", write text replace
        file write tab "\begin{table}[!htbp]" _n "\centering" _n
        file write tab "\caption{Lower-tail Pareto coefficients, bottom `t'\%, `data' `place' (`aggname_`agg'')}" _n
        file write tab "\label{tab:pareto_`data'_`agg'_p`tt'}" _n "\footnotesize" _n "\setlength{\tabcolsep}{3pt}" _n
        file write tab "\begin{tabular}{l*{`ny'}{c}}" _n "\hline\hline" _n
        foreach year of local years {
            file write tab " & `year'"
        }
        file write tab " \\" _n "\hline" _n
        foreach var of local vars_`agg' {
            local lab = subinstr("`l_`var''", "&", "\&", .)
            file write tab "`lab'"
            foreach year of local years {
                qui sum coef if agg == "`agg'" & var == "`var'" & year == `year' & thr == `t', meanonly
                local c ""
                if r(N) == 1 local c : display %4.2f r(mean)
                file write tab " & `c'"
            }
            file write tab " \\" _n
        }
        file write tab "\hline\hline" _n "\end{tabular}" _n "\end{table}" _n
        file close tab

        * ---- coef plot: one dot per year, light/top (early) to dark/bottom (late) ----
        local ylab ""
        local i = 0
        foreach var of local vars_`agg' {
            local ++i
            local ylab `"`ylab' `i' "`l_`var''""'
        }
        local plots ""
        local leg ""
        local n = 0
        foreach year of local years {
            local ++n
            local s = (`n' - 1)/(`ny' - 1)
            local r = round(170 - 160*`s')
            local g = round(205 - 165*`s')
            local b = round(245 - 150*`s')
            local plots `"`plots' (scatter ypos coef if agg == "`agg'" & thr == `t' & year == `year', msymbol(O) msize(medsmall) mcolor("`r' `g' `b'") mlcolor(white) mlwidth(vthin))"'
            local leg `"`leg' `n' "`year'""'
        }
        local ys = cond("`agg'" == "base", 7, 4.5)
        local lrows = cond(`ny' > 7, 2, 1)
        twoway `plots', yscale(reverse range(0.5 `=`nv' + 0.5')) ///
            ylabel(`ylab', angle(0) labsize(small) glcolor(gs14)) ytitle("") ///
            xtitle("Lower-tail Pareto coefficient") xlabel(, grid glcolor(gs15)) ///
            title("Pareto coefficients by year, bottom `t'%, `data' `place'", size(medium) color(black)) ///
            legend(order(`leg') rows(`lrows') size(small) position(6) region(lstyle(none))) ///
            graphregion(color(white)) plotregion(color(white)) xsize(9) ysize(`ys')
        graph export "$FIG/coefplot_`data'_`agg'_p`tt'.png", replace width(2400)
        graph drop _all
    }
}
