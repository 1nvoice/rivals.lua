// siem_hub key server
// node server.js   (usa ADMIN_TOKEN via env para proteger geracao de keys)
const express = require("express");
const fs = require("fs");
const path = require("path");
const crypto = require("crypto");

const app = express();
app.use(express.json());

const DB = path.join(__dirname, "store.json");
const ADMIN_TOKEN = process.env.ADMIN_TOKEN || "changeme";

function load() {
    try {
        return JSON.parse(fs.readFileSync(DB, "utf8"));
    } catch {
        return { keys: {} };
    }
}

function save(d) {
    fs.writeFileSync(DB, JSON.stringify(d, null, 2));
}

function newKey() {
    return crypto.randomBytes(9).toString("base64").replace(/[^a-zA-Z0-9]/g, "").slice(0, 16).toUpperCase();
}

// ---------- gerar key (protegido) ----------
app.post("/api/admin/genkey", (req, res) => {
    const { token, duration_hours } = req.body || {};
    if (token !== ADMIN_TOKEN) return res.status(403).json({ error: "forbidden" });
    const d = load();
    const key = newKey();
    const hours = Number(duration_hours) > 0 ? Number(duration_hours) : 24 * 30;
    d.keys[key] = {
        hwid: null,
        created: Date.now(),
        expires: Date.now() + hours * 3600 * 1000,
    };
    save(d);
    res.json({ key, expires: d.keys[key].expires });
});

// ---------- validacao (GET e POST) ----------
function validate(key, hwid) {
    if (!key) return { valid: false, reason: "sem key" };
    const d = load();
    const rec = d.keys[String(key).toUpperCase()];
    if (!rec) return { valid: false, reason: "key invalida" };
    if (rec.expires && Date.now() > rec.expires) return { valid: false, reason: "expirada" };
    if (hwid) {
        if (rec.hwid && rec.hwid !== hwid) return { valid: false, reason: "hwid diferente" };
        if (!rec.hwid) {
            rec.hwid = hwid;
            save(d);
        }
    }
    return { valid: true, expires: rec.expires };
}

app.get("/api/validate", (req, res) => {
    res.json(validate(req.query.key, req.query.hwid));
});

app.post("/api/validate", (req, res) => {
    const { key, hwid } = req.body || {};
    res.json(validate(key, hwid));
});

// ---------- revogar (protegido) ----------
app.post("/api/admin/revoke", (req, res) => {
    const { token, key } = req.body || {};
    if (token !== ADMIN_TOKEN) return res.status(403).json({ error: "forbidden" });
    const d = load();
    const k = String(key || "").toUpperCase();
    if (!d.keys[k]) return res.status(404).json({ error: "nao existe" });
    delete d.keys[k];
    save(d);
    res.json({ ok: true });
});

app.get("/", (_req, res) => res.send("siem key server up"));

const PORT = process.env.PORT || 3000;
app.listen(PORT, () => console.log("siem key server on http://127.0.0.1:" + PORT));
