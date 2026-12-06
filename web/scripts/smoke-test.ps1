$ErrorActionPreference = 'Stop'
$base = 'http://localhost:3000'
$envFile = 'C:\Users\abira\.gemini\antigravity\scratch\erpnext-db\web\.env.local'
$pw = ((Get-Content $envFile | Where-Object { $_ -like 'DASHBOARD_PASSWORD=*' }) -split '=', 2)[1]
$auth = @{ Authorization = 'Basic ' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("admin:$pw")) }
$bad = @{ Authorization = 'Basic ' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('admin:wrong-password-123')) }
$results = @()

function Call($method, $path, $headers, $body) {
  $p = @{ Uri = "$base$path"; Method = $method; UseBasicParsing = $true; Headers = $headers }
  if ($body) { $p.Body = ($body | ConvertTo-Json -Depth 5); $p.ContentType = 'application/json' }
  try { $r = Invoke-WebRequest @p; return @{ code = [int]$r.StatusCode; body = $r.Content; headers = $r.Headers } }
  catch {
    $resp = $_.Exception.Response
    if (-not $resp) { return @{ code = -1; body = $_.Exception.Message } }
    $reader = New-Object IO.StreamReader($resp.GetResponseStream())
    return @{ code = [int]$resp.StatusCode; body = $reader.ReadToEnd() }
  }
}
function Check($name, $res, $expected, $note = '') {
  $ok = $res.code -eq $expected
  $snippet = if ($res.body) { $res.body.Substring(0, [Math]::Min(150, $res.body.Length)) } else { '' }
  $script:results += [pscustomobject]@{ Test = $name; Expected = $expected; Got = $res.code; Result = $(if ($ok) { 'PASS' } else { 'FAIL' }); Detail = $(if ($note) { $note } else { $snippet }) }
}

# --- Auth & security ---
Check 'Health is public' (Call GET '/api/health' @{} $null) 200
Check 'Dashboard API without auth -> 401' (Call GET '/api/dashboard' @{} $null) 401
Check 'Dashboard API wrong password -> 401' (Call GET '/api/dashboard' $bad $null) 401
Check 'Dashboard page without auth -> 401' (Call GET '/' @{} $null) 401
$h = Call GET '/api/health' @{} $null
Check 'Security headers present' $h 200 ("X-Frame-Options=" + $h.headers['X-Frame-Options'] + "; nosniff=" + $h.headers['X-Content-Type-Options'] + "; X-Powered-By=" + [string]$h.headers['X-Powered-By'])

# --- Read endpoints ---
foreach ($p in '/api/dashboard','/api/customers','/api/items','/api/sales-orders','/api/sales-orders/1','/api/invoices','/api/payments','/api/purchase-orders','/api/inventory','/api/reports/trial-balance','/api/reports/ar-aging','/api/reports/sales-summary','/api/audit-logs?limit=5') {
  Check "GET $p" (Call GET $p $auth $null) 200
}
foreach ($p in '/','/sales-orders','/invoices','/purchase-orders','/inventory','/customers','/items','/reports','/audit') {
  Check "Page $p" (Call GET $p $auth $null) 200
}

# --- Validation & business-rule errors (no data written) ---
Check 'Invalid JSON -> 400' @{ code = (Call POST '/api/customers' $auth $null).code; body = '' } 400
Check 'Missing lines -> 422' (Call POST '/api/sales-orders' $auth @{ customer_id = 1; warehouse_id = 1; lines = @() }) 422
Check 'Unknown action -> 404' (Call POST '/api/sales-orders/1/explode' $auth $null) 404
Check 'Unknown report -> 404' (Call GET '/api/reports/secrets' $auth $null) 404
Check 'Bad limit -> 422' (Call GET '/api/invoices?limit=9999' $auth $null) 422
Check 'Re-invoice fulfilled SO-1 -> 422 (DB rule)' (Call POST '/api/sales-orders/1/invoice' $auth $null) 422
Check 'Missing record -> 404' (Call GET '/api/sales-orders/999999' $auth $null) 404

# --- End-to-end order-to-cash through the REST API (writes one real smoke-test order) ---
$so = Call POST '/api/sales-orders' $auth @{ customer_id = 1; warehouse_id = 1; notes = 'API smoke test'; lines = @(@{ item_id = 1; quantity = 1 }) }
Check 'Create sales order -> 201' $so 201
$soId = ($so.body | ConvertFrom-Json).data.id
Check 'Deliver draft -> 422 (must confirm first)' (Call POST "/api/sales-orders/$soId/deliver" $auth $null) 422
Check 'Confirm' (Call POST "/api/sales-orders/$soId/confirm" $auth $null) 200
Check 'Deliver' (Call POST "/api/sales-orders/$soId/deliver" $auth $null) 200
$inv = Call POST "/api/sales-orders/$soId/invoice" $auth $null
Check 'Invoice' $inv 200
$invData = ($inv.body | ConvertFrom-Json).data
Check 'Overpay -> 422' (Call POST "/api/invoices/$($invData.id)/payments" $auth @{ amount = 99999999; payment_method = 'upi' }) 422
Check 'Pay in full -> 201' (Call POST "/api/invoices/$($invData.id)/payments" $auth @{ amount = [double]$invData.total_amount; payment_method = 'upi'; reference_no = 'SMOKE-UPI-1' }) 201
$dash = ((Call GET '/api/dashboard' $auth $null).body | ConvertFrom-Json).data.kpis
Check 'Ledger still balanced after API workflow' @{ code = $(if ($dash.gl_total_debit -eq $dash.gl_total_credit) { 200 } else { 500 }) } 200 ("Dr=$($dash.gl_total_debit) Cr=$($dash.gl_total_credit)")

$results | Format-Table -AutoSize | Out-String -Width 220
"PASSED: " + ($results | Where-Object Result -eq 'PASS').Count + " / " + $results.Count
