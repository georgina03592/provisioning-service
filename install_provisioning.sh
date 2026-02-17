#!/bin/bash
set -e

echo "=== Provisioning Website Installer for FreePBX ==="

WEBROOT="/var/www/html"
APPDIR="$WEBROOT/provisioning"

echo "[1/6] Creating folders..."
mkdir -p "$APPDIR"/{templates,files,logs}

echo "[2/6] Writing PHP files..."

cat > "$APPDIR/index.php" <<'PHP'
<!doctype html>
<html>
<head>
  <meta charset="utf-8">
  <title>Provisioning Generator</title>
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <style>
    body { font-family: Arial, sans-serif; max-width: 880px; margin: 30px auto; padding: 0 16px; }
    label { display:block; margin-top: 12px; font-weight: 600; }
    input, select, textarea { width: 100%; padding: 10px; margin-top: 6px; box-sizing: border-box; }
    button { margin-top: 18px; padding: 12px 16px; font-weight: 700; cursor: pointer; }
    .hint { color:#555; font-size: 0.92em; margin-top: 4px; }
    .row { display:flex; gap: 14px; }
    .col { flex: 1; }
  </style>
</head>
<body>
  <h1>Provisioning Generator</h1>

  <form method="post" action="generate.php">
    <div class="row">
      <div class="col">
        <label>MAC Address</label>
        <input name="mac" placeholder="00:11:22:33:44:55" required>
        <div class="hint">Accepted: 00:11:22:33:44:55 or 001122334455</div>
      </div>
      <div class="col">
        <label>Vendor Template</label>
        <select name="template" required>
          <option value="yealink_t4x.xml">Yealink (T4x XML)</option>
          <option value="grandstream.cfg">Grandstream (CFG)</option>
          <option value="generic.cfg">Generic CFG</option>
        </select>
      </div>
    </div>

    <div class="row">
      <div class="col">
        <label>Extension</label>
        <input name="extension" placeholder="101" required>
      </div>
      <div class="col">
        <label>SIP Secret</label>
        <input name="secret" placeholder="Password" required>
      </div>
    </div>

    <label>PBX Server (default = this host)</label>
    <input name="server" placeholder="nwipbx.ddns.net">

    <label>Extra Options (optional)</label>
    <textarea name="extras" rows="4" placeholder="timezone=America/New_York"></textarea>

    <button type="submit">Generate Provision File</button>
  </form>
</body>
</html>
PHP

cat > "$APPDIR/generate.php" <<'PHP'
<?php
function clean_mac($mac) {
  $mac = strtoupper(trim($mac));
  $mac = preg_replace('/[^A-F0-9]/', '', $mac);
  if (strlen($mac) !== 12) return false;
  return $mac;
}
function safe_name($s) {
  return preg_replace('/[^a-zA-Z0-9_\-\.]/', '_', $s);
}

$mac = $_REQUEST['mac'] ?? '';
$template = $_REQUEST['template'] ?? '';
$extension = $_REQUEST['extension'] ?? '';
$secret = $_REQUEST['secret'] ?? '';
$server = $_REQUEST['server'] ?? '';
$extras = $_REQUEST['extras'] ?? '';

$mac_clean = clean_mac($mac);
if (!$mac_clean) die("Invalid MAC");

$template = safe_name($template);
$tpl_path = __DIR__ . "/templates/" . $template;
if (!file_exists($tpl_path)) die("Template not found");

if ($server == '') $server = $_SERVER['HTTP_HOST'];

$token = bin2hex(random_bytes(8));
$out_dir = __DIR__ . "/files/" . $token;
if (!mkdir($out_dir, 0775, true)) die("Failed to create output dir");

$tpl = file_get_contents($tpl_path);

$replacements = [
  "{{MAC}}" => $mac_clean,
  "{{EXTENSION}}" => $extension,
  "{{SECRET}}" => $secret,
  "{{SERVER}}" => $server,
  "{{EXTRAS}}" => $extras
];

$out = str_replace(array_keys($replacements), array_values($replacements), $tpl);

$filename = $mac_clean . "." . pathinfo($template, PATHINFO_EXTENSION);
$out_file = $out_dir . "/" . $filename;

file_put_contents($out_file, $out);

$link = "http://" . $_SERVER['HTTP_HOST'] . "/provisioning/files/" . $token . "/" . $filename;

echo "<h2>Provision File Created</h2>";
echo "<p><b>Link:</b> <a href='$link'>$link</a></p>";
echo "<pre>" . htmlspecialchars($out) . "</pre>";
PHP

echo "[3/6] Writing templates..."

cat > "$APPDIR/templates/generic.cfg" <<'EOF'
# Generic Provisioning File
# MAC={{MAC}}
server={{SERVER}}
user={{EXTENSION}}
secret={{SECRET}}
# extras:
{{EXTRAS}}
EOF

cat > "$APPDIR/templates/grandstream.cfg" <<'EOF'
# Grandstream example
P47={{EXTENSION}}
P35={{SECRET}}
P270={{SERVER}}
# extras:
{{EXTRAS}}
EOF

cat > "$APPDIR/templates/yealink_t4x.xml" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<y000000000000>
  <account>
    <register_name>{{EXTENSION}}</register_name>
    <user_name>{{EXTENSION}}</user_name>
    <password>{{SECRET}}</password>
    <sip_server>{{SERVER}}</sip_server>
  </account>
</y000000000000>
EOF

echo "[4/6] Setting permissions..."
# Try common FreePBX Apache user
chown -R asterisk:asterisk "$APPDIR" 2>/dev/null || true
chmod -R 750 "$APPDIR"
chmod -R 770 "$APPDIR/files" "$APPDIR/logs"

echo "[5/6] Disabling directory listing (Apache .htaccess)..."
cat > "$APPDIR/.htaccess" <<'EOF'
Options -Indexes
EOF

echo "[6/6] Done!"
echo "Open: http://<your-pbx>/provisioning/"
