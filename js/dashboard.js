const notice = document.getElementById("notice");

// Cartão de um pedido (usado pelo cliente e pelo prestador).
function requestCard(item, extra) {
    const photo = VP.el("div", {className: "card-photo"}, item.cover_photo ? "" : "Sem fotografia");
    if (item.cover_photo) {
        VP.showPhoto(item.cover_photo, (url) => { photo.style.backgroundImage = `url("${url}")`; });
    }
    return VP.el("a", {className: "card", href: VP.page.request(item.id)},
        photo,
        VP.el("div", {className: "card-body"},
            VP.el("div", {className: "card-top"},
                VP.el("h3", {className: "card-title"}, item.category),
                extra.badge
            ),
            VP.el("p", {className: "card-text"}, item.description),
            VP.el("div", {className: "card-meta"},
                VP.el("span", {}, `📍 ${item.municipality}${item.area_detail ? " · " + item.area_detail : ""}`),
                VP.el("span", {}, VP.date(item.created_at)),
                extra.meta
            )
        )
    );
}

function empty(text, link) {
    return VP.el("div", {className: "empty"}, text, link ? VP.el("div", {}, VP.el("a", {className: "link-accent", href: link[1]}, link[0])) : null);
}

// --- cliente ------------------------------------------------------------------

async function showClient(user) {
    document.getElementById("client-view").hidden = false;
    document.getElementById("client-hello").textContent = `Olá, ${user.name.split(" ")[0]}`;
    const requests = await VP.call("list_my_requests");
    const box = document.getElementById("client-cards");
    if (!requests.length) {
        box.replaceWith(empty("Ainda não fez nenhum pedido. Descreva o que precisa e os profissionais da sua zona enviam propostas.", ["Fazer o primeiro pedido →", VP.page.newRequest]));
        return;
    }
    box.replaceChildren(...requests.map((item) => {
        let badge = VP.badge(VP.REQUEST_STATUS, item.status);
        if (item.status === "aberta" && item.pending_proposals > 0) {
            badge = VP.el("span", {className: "badge amber"}, `${item.pending_proposals} proposta${item.pending_proposals > 1 ? "s" : ""} nova${item.pending_proposals > 1 ? "s" : ""}`);
        }
        return requestCard(item, {badge, meta: VP.el("span", {}, `${item.total_proposals} proposta(s)`)});
    }));
}

// --- prestador ----------------------------------------------------------------

let catalog = null;

async function showProvider(user) {
    document.getElementById("provider-view").hidden = false;
    document.getElementById("provider-hello").textContent = `Olá, ${user.name.split(" ")[0]}`;

    const board = await VP.call("provider_board");
    document.getElementById("provider-scope").textContent =
        `Categoria: ${board.category} · Concelhos: ${board.areas.length ? board.areas.join(", ") : "nenhum selecionado"}`;

    document.getElementById("count-opportunities").textContent = board.opportunities.length;
    document.getElementById("count-work").textContent = board.my_work.length;

    const opp = document.getElementById("opportunity-cards");
    opp.replaceChildren(...(board.opportunities.length
        ? board.opportunities.map((item) => requestCard(item, {
            badge: item.my_status === "nova_solicitada"
                ? VP.el("span", {className: "badge blue"}, "Cliente pediu nova proposta")
                : VP.el("span", {className: "badge green"}, "Novo"),
            meta: null
        }))
        : [empty("Não há pedidos abertos na sua categoria e concelhos neste momento. Quando um cliente fizer um pedido, ele aparece aqui.")]));

    const work = document.getElementById("work-cards");
    work.replaceChildren(...(board.my_work.length
        ? board.my_work.map((item) => {
            let badge = VP.badge(VP.PROPOSAL_STATUS, item.my_status);
            if (item.my_status === "aceita") badge = VP.badge(VP.REQUEST_STATUS, item.status);
            return requestCard(item, {badge, meta: VP.el("span", {}, `Proposta: ${VP.euros(item.my_amount_cents)}`)});
        })
        : [empty("Ainda não apresentou propostas. Abra um pedido em “Novos pedidos” para enviar a sua.")]));

    catalog = catalog || await SB.rpc("catalog", {}, {anonymous: true});
    const chips = document.getElementById("areas-chips");
    chips.replaceChildren(...catalog.municipalities.map((name) =>
        VP.el("label", {className: "chip"}, VP.el("input", {type: "checkbox", value: name, checked: board.areas.includes(name)}), name)
    ));
}

document.querySelectorAll(".tab").forEach((tab) => tab.addEventListener("click", () => {
    document.querySelectorAll(".tab").forEach((t) => t.classList.toggle("active", t === tab));
    document.querySelectorAll("[data-panel]").forEach((panel) => { panel.hidden = panel.dataset.panel !== tab.dataset.tab; });
}));

document.getElementById("save-areas").addEventListener("click", async () => {
    const box = document.getElementById("areas-notice");
    const areas = [...document.querySelectorAll("#areas-chips input:checked")].map((i) => i.value);
    try {
        await VP.call("set_my_areas", {p_areas: areas});
        VP.notice(box, "Concelhos guardados.", "success");
        await showProvider(await VP.me());
    } catch (error) {
        VP.notice(box, error.message);
    }
});

// --- arranque -------------------------------------------------------------------

(async () => {
    try {
        const user = await VP.me();
        if (user.account_type === "cliente") await showClient(user);
        else if (user.account_type === "prestador") await showProvider(user);
        else document.getElementById("admin-view").hidden = false;
    } catch (error) {
        VP.notice(notice, error.message);
    }
})();
