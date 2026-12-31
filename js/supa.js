// Ligação ao Supabase sem bibliotecas externas: login (Auth), funções do banco
// (RPC) e fotografias (Storage), através das APIs HTTP do Supabase.
//
// A sessão (código de acesso) fica guardada neste navegador (localStorage) e é
// renovada automaticamente antes de expirar.

const SB = (() => {
    const cfg = window.VP_CONFIG || {};
    const URL_BASE = String(cfg.supabaseUrl || "").replace(/\/+$/, "");
    const KEY = cfg.supabaseKey || "";
    const STORE = "vp_sessao";
    const BUCKET = "request-photos";

    const configured = /^https?:\/\//.test(URL_BASE) && !URL_BASE.includes("SEU-PROJETO") && KEY && !KEY.startsWith("COLE_AQUI");

    class AuthRequired extends Error {}

    function loadSession() {
        try { return JSON.parse(localStorage.getItem(STORE)); } catch { return null; }
    }

    function saveSession(session) {
        try {
            if (session) localStorage.setItem(STORE, JSON.stringify(session));
            else localStorage.removeItem(STORE);
        } catch { /* navegador sem armazenamento: a sessão dura só esta página */ }
    }

    function toSession(data) {
        if (!data || !data.access_token) return null;
        const now = Math.floor(Date.now() / 1000);
        return {
            access_token: data.access_token,
            refresh_token: data.refresh_token,
            expires_at: data.expires_at || now + (data.expires_in || 3600),
            user: data.user ? {id: data.user.id, email: data.user.email} : null
        };
    }

    // Mensagens do Supabase traduzidas para o utilizador.
    const AUTH_MESSAGES = [
        [/invalid login credentials|invalid_credentials/i, "E-mail ou senha incorretos."],
        [/already registered|user_already_exists|email_exists/i, "Já existe uma conta com este e-mail. Entre com a sua senha."],
        [/email not confirmed|email_not_confirmed/i, "Confirme o seu e-mail antes de entrar (veja a sua caixa de correio, incluindo o spam)."],
        [/password should be|weak_password/i, "A senha deve ter pelo menos 8 caracteres."],
        [/rate limit|over_.*rate_limit|too many/i, "Demasiadas tentativas. Aguarde alguns minutos e tente novamente."],
        [/database error saving new user|unexpected_failure/i, "Não foi possível criar a conta. Verifique os dados e tente novamente."],
        [/invalid.*email|email_address_invalid/i, "Introduza um e-mail válido."],
        [/payload too large|maximum allowed size|entity too large/i, "Cada fotografia pode ter no máximo 5 MB."],
        [/mime type|invalid_mime_type/i, "As fotografias têm de ser JPEG, PNG ou WebP."],
        [/failed to fetch|networkerror|load failed/i, "Sem ligação ao servidor. Verifique a internet e tente novamente."]
    ];

    // text: mensagem original; extra: código técnico (só para reconhecer o erro).
    function friendly(text, extra = "") {
        for (const [pattern, message] of AUTH_MESSAGES) {
            if (pattern.test(`${text} ${extra}`)) return message;
        }
        return text || "Ocorreu um erro. Tente novamente.";
    }

    async function call(path, {method = "POST", body, token, headers = {}, raw = false} = {}) {
        let response;
        try {
            response = await fetch(URL_BASE + path, {
                method,
                // A chave pública vai só no "apikey"; o "Authorization" leva a sessão do utilizador.
                headers: {apikey: KEY, ...(token ? {Authorization: `Bearer ${token}`} : {}), ...headers},
                body
            });
        } catch (error) {
            throw new Error(friendly(String(error && error.message)));
        }
        if (raw && response.ok) return response;
        const text = await response.text();
        let data = null;
        try { data = text ? JSON.parse(text) : null; } catch { data = text; }
        if (!response.ok) {
            const message = data && typeof data === "object"
                ? (data.message || data.msg || data.error_description || data.error || "")
                : String(data || "");
            const code = data && typeof data === "object" ? (data.error_code || data.code || "") : "";
            const error = new Error(friendly(message, code));
            error.status = response.status;
            error.raw = message;
            throw error;
        }
        return data;
    }

    const json = (obj) => ({body: JSON.stringify(obj), headers: {"Content-Type": "application/json"}});

    // --- Auth ------------------------------------------------------------------

    async function signUp(email, password, data) {
        const result = await call("/auth/v1/signup", json({email, password, data}));
        const session = toSession(result);
        saveSession(session);
        return {session: Boolean(session)};
    }

    async function signIn(email, password) {
        const result = await call("/auth/v1/token?grant_type=password", json({email, password}));
        saveSession(toSession(result));
    }

    async function refresh(session) {
        try {
            const result = await call("/auth/v1/token?grant_type=refresh_token", json({refresh_token: session.refresh_token}));
            const next = toSession(result);
            saveSession(next);
            return next;
        } catch {
            saveSession(null);
            return null;
        }
    }

    async function token() {
        let session = loadSession();
        if (!session) return null;
        if (session.expires_at - 60 < Date.now() / 1000) session = await refresh(session);
        return session ? session.access_token : null;
    }

    async function signOut() {
        const session = loadSession();
        saveSession(null);
        if (session) {
            try { await call("/auth/v1/logout", {token: session.access_token}); } catch { /* sessão já inválida */ }
        }
    }

    // --- Funções do banco (RPC) --------------------------------------------------

    async function rpc(name, args = {}, {anonymous = false} = {}) {
        const access = anonymous ? null : await token();
        if (!anonymous && !access) throw new AuthRequired("Sessão não iniciada.");
        try {
            return await call(`/rest/v1/rpc/${name}`, {...json(args), token: access});
        } catch (error) {
            // Código de acesso expirado entretanto: renova uma vez e repete.
            if (!anonymous && error.status === 401 && /jwt/i.test(error.raw || "")) {
                const session = await refresh(loadSession() || {});
                if (!session) throw new AuthRequired("Sessão não iniciada.");
                return call(`/rest/v1/rpc/${name}`, {...json(args), token: session.access_token});
            }
            if (/Sessão não iniciada/.test(error.message)) throw new AuthRequired(error.message);
            throw error;
        }
    }

    // --- Fotografias (Storage) ----------------------------------------------------

    function objectPath(path) {
        return path.split("/").map(encodeURIComponent).join("/");
    }

    async function uploadPhoto(path, file) {
        const access = await token();
        if (!access) throw new AuthRequired("Sessão não iniciada.");
        await call(`/storage/v1/object/${BUCKET}/${objectPath(path)}`, {
            body: file, token: access, headers: {"Content-Type": file.type, "x-upsert": "false"}
        });
    }

    async function removePhotos(paths) {
        const access = await token();
        if (!access || !paths.length) return;
        try {
            await call(`/storage/v1/object/${BUCKET}`, {method: "DELETE", token: access, ...json({prefixes: paths})});
        } catch { /* limpeza opcional */ }
    }

    // As fotografias são privadas: descarregadas com a sessão e mostradas a partir
    // de um endereço temporário (blob:) do próprio navegador.
    const photoCache = new Map();
    function photoUrl(path) {
        if (!photoCache.has(path)) {
            photoCache.set(path, (async () => {
                const access = await token();
                const response = await call(`/storage/v1/object/authenticated/${BUCKET}/${objectPath(path)}`,
                    {method: "GET", token: access, raw: true});
                return URL.createObjectURL(await response.blob());
            })().catch((error) => { photoCache.delete(path); throw error; }));
        }
        return photoCache.get(path);
    }

    return {
        configured, AuthRequired, signUp, signIn, signOut, rpc, uploadPhoto, removePhotos, photoUrl,
        hasSession: () => Boolean(loadSession()),
        userId: () => (loadSession() && loadSession().user ? loadSession().user.id : null)
    };
})();
