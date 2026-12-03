//------------------------------------------------------------------------------
* HFCS (Germany) lower-tail Pareto: eyeball tests, coefficient tables, coef plots
*
* Reads $RAW/HFCS_final.dta directly (as create_HFCS_pareto.do does). Rescaled and
* reweighted data only (_adj_wid variables, w_hfcs_wid); donations are never adjusted.
* Sample: reference person aged 19-80 and nonzero food at home (pareto_HFCS_waves.R),
* total consumption >= 1000, and nonzero spending on the category.
* Estimator: weighted reg of ln(CDF) on ln(x) over percentiles <= t (unweighted
* percentiles, as xtile does), t set in local thresholds.
*
* Produces ONLY, for each aggregation (base, agg):
*   $FIG/eyeball_HFCS_<agg>_<category>_<eye_year>.png   one per category
*   $FIG/coefplot_HFCS_<agg>_p<t>.png                   one per threshold, all waves
*   $TAB/pareto_HFCS_<agg>_p<t>.tex                     one per threshold, all waves
//------------------------------------------------------------------------------

args root                   // optional: do create_HFCS_eyeball_tables.do "C:/other/root"
clear all
set more off
set varabbrev off
set sortseed 20231109       // cumul splits ties by sort order: make that reproducible

** dirs

global ROOT = "C:/Users/G1SAM03/FRBC Dropbox/Sam Moore/Nico/HFCS_pareto"
if `"`root'"' != "" global ROOT = `"`root'"'
global RAW   = "$ROOT/raw"
global FIG   = "$ROOT/figures"
global TAB   = "$ROOT/tables"
cap mkdir "$FIG"
cap mkdir "$TAB"

** switches

local years 2014 2017 2021 2023
local eye_year = 2023          // wave shown in the eyeball tests
local thresholds 5 10          // percentile(s) used: integers 1-99, ascending, up to 4
local min_total = 1000          // drop if total consumption is below this (EUR/year)
local pool_imps = 0            // 0: average coefficients over implicates; 1: pool them
local data   "HFCS"
local place  "Germany"
local cur    "EUR"

** rescaled (reporting) and reweighted (representation, WID weights) data only
local sfx "_adj_wid"
local wv  "w_hfcs_wid"

** aggregations
* agg: housing = rent + imputed rent + utilities (LCF housing also includes fuel & power);
*      other = donations + vehicles + art & valuables + other goods & services

local vars_base food_home utilities housing donations vehicle art oth_gs total
local vars_agg  a_food a_housing a_other a_total

local l_food_home "Food at home"
local l_utilities "Utilities"
local l_housing   "Housing (rent + imputed rent)"
local l_donations "Donations"
local l_vehicle   "Vehicles (flow)"
local l_art       "Art & other valuables (flow)"
local l_oth_gs    "Other goods & services"
local l_total     "Total consumption"
local l_a_food    "Food at home"
local l_a_housing "Housing & utilities"
local l_a_other   "All other goods & services"
local l_a_total   "Total consumption"

local aggname_base "7 categories and total"
local aggname_agg  "food, housing, other and total"

//------------------------------------------------------------------------------
** Data
//------------------------------------------------------------------------------

tempfile clean coefs

use "$RAW/HFCS_final.dta", clear
keep if sa0100 == "DE"
gen byte _wave = 0
foreach year of local years {
    count if year == `year'
    if r(N) == 0 {
        di as error "wave `year' not found for DE in HFCS_final.dta"
        exit 459
    }
    replace _wave = 1 if year == `year'
}
keep if _wave

** sample selection (pareto_HFCS_waves.R): age and nonzero food at home
cap destring ra0300 im0100, replace
keep if inrange(ra0300, 19, 80)
drop if conso_food_home == 0 | missing(conso_food_home)
tab year

** the art variable is abbreviated in the .dta: find its full name
ds conso_flow_art_valuab*`sfx'
local artvar `r(varlist)'
if `: word count `artvar'' != 1 {
    di as error "expected one conso_flow_art_valuab*`sfx' variable, found: `artvar'"
    exit 459
}

gen int    imp = im0100
if `pool_imps' replace imp = 1
gen double wt  = `wv'
gen double food_home = conso_food_home`sfx'
gen double utilities = conso_utilities`sfx'
gen double housing   = rent`sfx' + imputed_rent`sfx'
gen double donations = conso_donations            // never adjusted
gen double vehicle   = conso_flow_vehicle`sfx'
gen double art       = `artvar'
gen double oth_gs    = conso_oth_gs_total`sfx'
gen double total     = conso_total_final`sfx'

** outliers. Stops if the rule bites on many households: 1000 assumes EUR per YEAR
count if total < `min_total'
if r(N) > 0.05*_N {
    di as error "total < `min_total' for more than 5% of obs: check the units of conso_total_final"
    exit 459
}
drop if total < `min_total'

drop if missing(wt) | wt <= 0

gen double a_food     = food_home
egen double a_housing = rowtotal(housing utilities), missing
egen double a_other   = rowtotal(donations vehicle art oth_gs), missing
gen double a_total    = total

** check: do the parts add up to the total?
gen double _gap = (a_food + a_housing + a_other)/a_total - 1
di as text "Relative gap, food + housing + other vs total:"
sum _gap, detail

sort year im0100 sa0010
keep year imp wt `vars_base' `vars_agg'
save `clean'

//------------------------------------------------------------------------------
** Coefficients for all years, eyeball tests for `eye_year'
//------------------------------------------------------------------------------

tempname post
postfile `post' str4 agg str20 var int pos int year int imp int thr double coef using `coefs'

local nt   : word count `thresholds'
local tmax : word `nt' of `thresholds'
local colors `" "42 120 214" "235 104 52" "27 135 90" "120 70 160" "'

levelsof imp, local(imps)
local imp1 : word 1 of `imps'

foreach agg in base agg {
    local pos = 0
    foreach var of local vars_`agg' {
        local ++pos
        foreach year of local years {
            foreach imp of local imps {

                use year imp wt `var' if year == `year' & imp == `imp' & `var' != 0 ///
                    & !missing(`var') using `clean', clear
                if _N == 0 {
                    di as error "no observations: `var' `year' `imp'"
                    continue
                }

                cumul `var' [aw = wt], gen(cdf)
                gen double ln_x   = ln(`var')
                gen double ln_cdf = ln(cdf)

                * upper bounds of the bottom t percent (same cut-offs as xtile, n(100))
                _pctile `var', p(`thresholds')
                * tail flags straight from r(): a local would round the cut-off and can drop
                * households tied at it. The c locals only position the vertical lines
                local j = 0
                foreach t of local thresholds {
                    local ++j
                    gen byte tail`t' = `var' <= r(r`j')
                    local c`t' = r(r`j')
                }

                foreach t of local thresholds {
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
                local anymiss = 0
                foreach t of local thresholds {
                    if missing(`b`t'') local anymiss = 1
                }
                if `anymiss' {
                    di as error "no eyeball test for `var': slope not estimated"
                    continue
                }

                * ---- eyeball test: whole distribution (left), bottom `tmax'% (right) ----
                qui keep if `var' > 0
                foreach panel in whole bottom {

                    local cond ""
                    local ttl "Whole distribution"
                    if "`panel'" == "bottom" {
                        local cond "if tail`tmax'"
                        local ttl "Bottom `tmax'%"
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
                    foreach t of local thresholds {
                        local fxl = max(`xlo',  exp((ln(`ylo') - `a`t'')/`b`t''))
                        local fxr = min(`xend', exp((ln(`yhi') - `a`t'')/`b`t''))
                        local fyl = exp(`a`t'' + `b`t''*ln(`fxl'))
                        local fyr = exp(`a`t'' + `b`t''*ln(`fxr'))
                        local fit`t' "`fyl' `fxl' `fyr' `fxr'"
                        local s`t' : display %5.2f `b`t''
                        local s`t' = trim("`s`t''")
                    }

                    local lines ""
                    local fits ""
                    local leg1 ""
                    local leg2 ""
                    local j = 0
                    foreach t of local thresholds {
                        local ++j
                        local col : word `j' of `colors'
                        local pat : word `j' of shortdash dash longdash dash_dot
                        local lines `"`lines' (pci `ylo' `c`t'' `yhi' `c`t'', lcolor("`col'") lpattern(`pat') lwidth(medthick))"'
                        local fits  `"`fits' (pci `fit`t'', lcolor("`col'") lpattern(solid) lwidth(medthick))"'
                        local n1 = `j' + 1
                        local n2 = `j' + 1 + `nt'
                        local leg1 `"`leg1' `n1' "Percentile `t'""'
                        local leg2 `"`leg2' `n2' "Fit, bottom `t'% (slope `s`t'')""'
                    }

                    twoway (scatter cdf `var' `cond', msymbol(Oh) msize(vsmall) mcolor(gs9)) `lines' `fits', ///
                        xscale(log range(`xlo' `xend')) yscale(log)                            ///
                        xlabel(`xl', labsize(small)) ylabel(`yl', angle(0) labsize(small) glcolor(gs15)) ///
                        xtitle("`cur' per year (log scale)") ytitle("Empirical CDF (log scale)") ///
                        title("`ttl'", size(medium) color(black))                              ///
                        legend(order(`leg1' `leg2') rows(2) size(small) position(6) region(lstyle(none))) ///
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

    foreach t of local thresholds {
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
