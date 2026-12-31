// Funções partilhadas pelas páginas da plataforma.
// Regra: dados vindos do servidor são sempre inseridos com textContent
// (nunca innerHTML), para que nunca sejam interpretados como HTML.

const VP = {};

VP.page = {
    home: "index.html",
    login: "entrar.html",
    account: "conta.html",
    dashboard: "painel.html",
    newRequest: "pedido-novo.html",
    request: (id) => `pedido.html?id=${encodeURIComponent(id)}`,
    register: (type) => `cadastro.html?tipo=${type}`,
    guide: "como-funciona-prestadores.html",
    privacy: "privacidade.html"
};

// Chama uma função do banco. Sem sessão, leva o utilizador para "Entrar".
VP.call = async function (name, args = {}, options = {}) {
    try {
        return await SB.rpc(name, args, options);
    } catch (error) {
        if (error instanceof SB.AuthRequired) {
            location.replace(VP.page.login);
        }
        throw error;
    }
};

VP.euros = function (cents) {
    if (cents === null || cents === undefined) return "—";
    return (cents / 100).toLocaleString("pt-PT", {style: "currency", currency: "EUR"});
};

VP.date = function (iso) {
    if (!iso) return "";
    return new Date(iso).toLocaleString("pt-PT", {day: "2-digit", month: "2-digit", year: "numeric", hour: "2-digit", minute: "2-digit"});
};

VP.REQUEST_STATUS = {
    aberta: ["Aberta", "blue"],
    fechada: ["Negócio fechado", "green"],
    concluida: ["Serviço realizado", "green"],
    cancelada: ["Cancelada", "red"]
};

VP.PROPOSAL_STATUS = {
    apresentada: ["À espera de resposta", "amber"],
    recusada: ["Recusada", "red"],
    nova_solicitada: ["Nova proposta pedida", "blue"],
    aceita: ["Aceite", "green"],
    nao_selecionada: ["Não selecionada", ""],
    cancelada: ["Pedido cancelado", ""]
};

VP.EVENT_LABELS = {
    solicitacao_criada: "Solicitação criada",
    solicitacao_encaminhada: "Solicitação encaminhada a prestadores",
    proposta_apresentada: "Proposta apresentada",
    proposta_recusada: "Proposta recusada",
    nova_proposta_solicitada: "Nova proposta solicitada",
    proposta_aceita: "Proposta aceite",
    negocio_fechado: "Negócio fechado",
    contacto_partilhado: "Contactos partilhados",
    servico_realizado: "Serviço realizado",
    solicitacao_cancelada: "Solicitação cancelada"
};

// Cria um elemento: VP.el("div", {className: "x"}, "texto", outroElemento)
VP.el = function (tag, props, ...children) {
    const node = document.createElement(tag);
    for (const [key, value] of Object.entries(props || {})) {
        if (value === undefined || value === null || value === false) continue;
        if (key === "dataset") Object.assign(node.dataset, value);
        else if (key.startsWith("on")) node.addEventListener(key.slice(2), value);
        else if (key in node) node[key] = value;
        else node.setAttribute(key, value);
    }
    for (const child of children.flat()) {
        if (child === null || child === undefined || child === false) continue;
        node.append(child instanceof Node ? child : document.createTextNode(String(child)));
    }
    return node;
};

VP.badge = function (map, status) {
    const [label, color] = map[status] || [status, ""];
    return VP.el("span", {className: `badge ${color}`}, label);
};

VP.notice = function (box, message, kind = "error") {
    box.textContent = message;
    box.className = `notice ${kind}`;
    box.hidden = false;
    box.scrollIntoView({block: "nearest", behavior: "smooth"});
};

// Mostra uma fotografia privada (descarregada com a sessão) num elemento.
VP.showPhoto = function (path, apply) {
    SB.photoUrl(path).then(apply).catch(() => {});
};

// Cabeçalho com sessão: mostra "Painel", "Conta" e "Sair".
VP.sessionNav = function (nav) {
    nav.replaceChildren(
        VP.el("a", {className: "nav-link", href: VP.page.dashboard}, "Painel"),
        VP.el("a", {className: "nav-link", href: VP.page.account}, "Conta"),
        VP.el("a", {className: "nav-link", href: "#", onclick: async (e) => {
            e.preventDefault();
            await SB.signOut();
            location.href = VP.page.home;
        }}, "Sair")
    );
};

VP.me = async function () {
    const user = await VP.call("me");
    const nav = document.getElementById("session-nav");
    if (nav) VP.sessionNav(nav);
    return user;
};

// Aviso quando o site ainda não foi ligado ao projeto Supabase (js/config.js).
document.addEventListener("DOMContentLoaded", () => {
    if (!SB.configured) {
        const box = VP.el("div", {className: "notice error", style: "margin:16px"},
            "Site ainda não configurado: preencha o endereço e a chave pública do Supabase em js/config.js.");
        document.body.prepend(box);
    }
});
