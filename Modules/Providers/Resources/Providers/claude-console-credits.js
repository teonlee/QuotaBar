// The monthly API credit of a Claude login's Console organization, as the
// Console itself reports it, read from ay-gateway's
// GET /v1/claude/credits (the tanguc/ay-gateway fork). Nothing is estimated:
// what is left, the grant and its expiry are the Console's own figures. A
// login with no Console account named shows nothing; an account the gateway
// can't read says why.
function read(response, context) {
    var values = context.values || {};
    var name = String(values.account || '').trim().toLowerCase();
    if (!name) return { quotas: [] };

    var body;
    try { body = JSON.parse(response.text || ''); } catch (e) { body = null; }
    if (!body || typeof body !== 'object' || !Array.isArray(body.data)) {
        return { error: { parseFailed: "Failed to parse the gateway's Claude credit balance" } };
    }
    var account = body.data.filter(function (entry) {
        return entry && String(entry.name || '').trim().toLowerCase() === name;
    })[0];
    if (!account) return { quotas: [] };
    if (account.error) return { error: { sessionExpired: 'Claude Console: ' + account.error } };

    var quotas = [];
    (account.organizations || []).forEach(function (org) {
        if (!org || org.error) return;
        var purchased = (org.purchased_credits || []).reduce(function (sum, credit) {
            return sum + (Number(credit && credit.remaining) || 0);
        }, 0);
        (org.plan_credits || []).forEach(function (credit) {
            if (!credit || credit.remaining === undefined || credit.granted === undefined) return;
            var expires = Date.parse(credit.expires_at || '');
            var text = 'API credit $' + credit.remaining + ' of $' + credit.granted;
            if (purchased > 0) text += ' · purchased $' + purchased.toFixed(2);
            var quota = {
                type: 'time', name: 'API credits',
                left: { money: String(credit.remaining), of: String(credit.granted), currency: credit.currency || 'USD' },
                resetText: text
            };
            if (!isNaN(expires)) quota.resetsAt = expires / 1000;
            quotas.push(quota);
        });
    });
    return { quotas: quotas };
}
