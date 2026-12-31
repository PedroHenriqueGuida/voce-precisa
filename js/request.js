const requestId = Number(new URLSearchParams(location.search).get("id"));
const notice = document.getElementById("notice");
const $ = (id) => document.getElementById(id);
const {el} = VP;
let consentTexts = null;

async function act(promise, successMessage) {
    try {
        await promise;
        await load();
        if (successMessage) VP.notice(notice, successMessage, "success");
    } catch (error) {
        VP.notice(notice, error.message);
    }
}

function field(label, input) {
    return el("label", {}, label, input);
}

// --- partes comuns ----------------------------------------------------------------

function renderRequest(view) {
    const r = view.request;
    $("req-number").textContent = `PEDIDO N.º ${r.id}`;
    $("req-status").replaceChildren(VP.badge(VP.REQUEST_STATUS, r.status));
    $("req-category").textContent = r.category;
    const meta = [
        el("span", {}, `📍 ${r.municipality}${r.area_detail ? " · " + r.area_detail : ""}`),
        el("span", {}, `Publicado em ${VP.date(r.created_at)}`)
    ];
    if (view.role === "provider" && view.client) meta.push(el("span", {}, `Cliente: ${view.client.name}`));
    $("req-meta").replaceChildren(...meta);
    $("req-description").textContent = r.description;
    // Fotografias privadas: descarregadas com a sessão e mostradas por um endereço blob:.
    $("req-photos").replaceChildren(...view.photos.map((path) => {
        const img = el("img", {alt: "Fotografia do pedido"});
        const link = el("a", {href: "#", target: "_blank", rel: "noopener"}, img);
        VP.showPhoto(path, (url) => { img.src = url; link.href = url; });
        return link;
    }));
    $("req-photos").hidden = !view.photos.length;
    document.title = `${r.category} — Você Precisa`;

    $("timeline").replaceChildren(...view.events.slice().reverse().map((e) => {
        let text = VP.EVENT_LABELS[e.type] || e.type;
        if (e.type === "solicitacao_encaminhada" && e.details && view.role !== "provider") {
            text += ` (${e.details.prestadores})`;
        }
        if (e.details && e.details.valor_cents) text += ` · ${VP.euros(e.details.valor_cents)}`;
        if (e.details && e.details.valor_final_cents) text += ` · ${VP.euros(e.details.valor_final_cents)}`;
        return el("li", {}, text, el("small", {}, VP.date(e.created_at)));
    }));
}

function proposalBox(p, highlight) {
    return el("div", {className: `proposal${highlight ? " highlight" : ""}`},
        el("div", {className: "proposal-head"},
            el("div", {},
                el("div", {className: "amount"}, VP.euros(p.amount_cents)),
                el("div", {className: "card-meta"}, el("span", {}, p.provider_name + (p.provider_company ? ` · ${p.provider_company}` : "")), el("span", {}, VP.date(p.created_at)))
            ),
            VP.badge(VP.PROPOSAL_STATUS, p.status)
        ),
        el("p", {}, p.description),
        p.client_note ? el("p", {className: "help"}, `Mensagem do cliente: ${p.client_note}`) : null
    );
}

function contactPanel(title, name, phone, note) {
    const panel = $("contact-panel");
    panel.hidden = false;
    panel.replaceChildren(el("div", {className: "contact"},
        el("span", {className: "eyebrow"}, title),
        el("h3", {style: "margin:8px 0 0"}, name),
        el("a", {className: "phone", href: `tel:${phone.replace(/\s+/g, "")}`}, phone),
        el("p", {className: "help"}, note)
    ));
}

// --- cliente ------------------------------------------------------------------------

function renderOwner(view) {
    const r = view.request;
    const panel = $("proposals-panel");
    panel.hidden = false;
    const proposals = view.proposals;

    const title = el("h2", {}, "Propostas recebidas");
    let intro;
    if (r.status === "aberta" && !proposals.length) {
        intro = el("p", {}, view.recipients
            ? `O seu pedido foi enviado a ${view.recipients} profissional(is) da zona. As propostas aparecem aqui assim que chegarem.`
            : "Ainda não há profissionais registados para este tipo de serviço no seu concelho. Assim que houver, o pedido chega até eles.");
    }

    const items = proposals.map((p) => {
        const box = proposalBox(p, p.status === "aceita");
        if (view.role === "owner" && r.status === "aberta" && p.status === "apresentada") box.append(ownerActions(p));
        return box;
    });
    panel.replaceChildren(title, intro || "", ...items);

    const accepted = proposals.find((p) => p.status === "aceita");
    if (accepted && accepted.provider_phone) {
        contactPanel("O SEU PROFISSIONAL", accepted.provider_name + (accepted.provider_company ? ` · ${accepted.provider_company}` : ""),
            accepted.provider_phone, "O profissional também já tem o seu telefone para combinarem o serviço. O pagamento é feito diretamente ao profissional, depois do trabalho.");
    } else {
        $("contact-panel").hidden = true;
    }

    const actions = $("actions-panel");
    if (view.role === "owner" && r.status === "aberta") {
        actions.hidden = false;
        actions.replaceChildren(
            el("h3", {}, "Já não precisa?"),
            el("p", {}, "Ao cancelar, o pedido deixa de estar visível para os profissionais e a autorização de partilha do telefone é revogada."),
            el("button", {className: "button danger", type: "button", onclick: () => {
                if (confirm("Cancelar este pedido?")) act(VP.call("cancel_request", {p_request_id: r.id}), "Pedido cancelado.");
            }}, "Cancelar pedido")
        );
    } else {
        actions.hidden = true;
    }
    renderSummary(view);
}

function ownerActions(p) {
    const wrap = el("div", {});
    const buttons = el("div", {className: "row-actions"});
    const area = el("div", {});

    const showAccept = () => {
        const check = el("input", {type: "checkbox"});
        area.replaceChildren(el("div", {className: "inline-form"},
            el("div", {className: "consent", style: "margin:0 0 12px"},
                el("label", {className: "checkline"}, check, el("span", {}, consentTexts.aceitacao))),
            el("div", {className: "row-actions"},
                el("button", {className: "button primary", type: "button", onclick: () => {
                    if (!check.checked) return VP.notice(notice, "Para aceitar, confirme a autorização de partilha do telefone com este prestador.");
                    act(VP.call("accept_proposal", {p_proposal_id: p.id, p_consent: true}), "Proposta aceite! Já pode contactar o profissional.");
                }}, "Confirmar e aceitar"),
                el("button", {className: "button secondary", type: "button", onclick: () => area.replaceChildren()}, "Voltar")
            )));
    };

    const showNew = () => {
        const note = el("textarea", {rows: 3, maxLength: 500, placeholder: "Opcional: diga ao profissional o que gostaria de ver de diferente."});
        area.replaceChildren(el("div", {className: "inline-form"},
            field("Mensagem para o profissional", note),
            el("div", {className: "row-actions"},
                el("button", {className: "button primary", type: "button", onclick: () =>
                    act(VP.call("ask_new_proposal", {p_proposal_id: p.id, p_note: note.value}), "Pedido de nova proposta enviado.")}, "Pedir nova proposta"),
                el("button", {className: "button secondary", type: "button", onclick: () => area.replaceChildren()}, "Voltar")
            )));
    };

    buttons.append(
        el("button", {className: "button primary", type: "button", onclick: showAccept}, "Aceitar"),
        el("button", {className: "button secondary", type: "button", onclick: showNew}, "Pedir outra proposta"),
        el("button", {className: "button danger", type: "button", onclick: () => {
            if (confirm("Recusar esta proposta? O profissional deixa de poder propor neste pedido.")) act(VP.call("reject_proposal", {p_proposal_id: p.id}), "Proposta recusada.");
        }}, "Recusar")
    );
    wrap.append(buttons, area);
    return wrap;
}

// --- prestador ------------------------------------------------------------------------

function renderProvider(view) {
    const r = view.request;
    const panel = $("proposals-panel");
    panel.hidden = false;
    const mine = view.proposals;
    const children = [el("h2", {}, mine.length ? "A sua proposta" : "Enviar proposta")];

    mine.slice().reverse().forEach((p, index) => children.push(proposalBox(p, index === 0 && p.status === "aceita")));

    if (view.can_propose) {
        const amount = el("input", {name: "amount", inputMode: "decimal", placeholder: "Ex.: 120 ou 120,50", required: true});
        const description = el("textarea", {name: "description", rows: 4, maxLength: 1500, placeholder: "O que inclui: deslocação, materiais, tempo estimado, quando pode fazer…", required: true});
        const latest = mine[mine.length - 1];
        children.push(el("form", {className: mine.length ? "inline-form" : "", onsubmit: (e) => {
            e.preventDefault();
            act(VP.call("submit_proposal", {p_request_id: r.id, p_amount: amount.value, p_description: description.value}), "Proposta enviada ao cliente.");
        }},
            latest && latest.status === "nova_solicitada" ? el("p", {}, "O cliente pediu uma nova proposta. Envie uma versão revista.") : el("p", {}, "Indique um valor estimado e explique o que está incluído. O cliente decide se aceita."),
            field("Valor estimado (€)", amount),
            field("Descrição da proposta", description),
            el("button", {className: "button primary submit", type: "submit"}, "Enviar proposta")
        ));
    } else if (r.status === "aberta" && mine.length && mine[mine.length - 1].status === "apresentada") {
        children.push(el("p", {className: "help"}, "A aguardar a resposta do cliente."));
    } else if (!view.is_selected && mine.length && r.status !== "aberta") {
        children.push(el("p", {className: "help"}, "Este pedido foi entregue a outro profissional ou foi cancelado."));
    }
    panel.replaceChildren(...children);

    // Contacto e registo do serviço
    if (view.is_selected && view.client && view.client.phone) {
        contactPanel("CONTACTO DO CLIENTE", view.client.name, view.client.phone,
            "Ligue ao cliente para combinar o serviço. O pagamento é feito diretamente pelo cliente, depois do trabalho.");
    } else {
        $("contact-panel").hidden = true;
    }

    const actions = $("actions-panel");
    if (view.is_selected && r.status === "fechada") {
        const amount = el("input", {inputMode: "decimal", placeholder: "Ex.: 150", required: true});
        actions.hidden = false;
        actions.replaceChildren(el("h2", {}, "Serviço realizado?"),
            el("p", {}, `Depois de fazer o trabalho e receber o pagamento, registe aqui o valor cobrado. A comissão da plataforma é de ${r.commission_rate_percent}% sobre esse valor.`),
            el("form", {onsubmit: (e) => {
                e.preventDefault();
                if (confirm("Confirmar que o serviço foi realizado?")) act(VP.call("complete_request", {p_request_id: r.id, p_final_amount: amount.value}), "Serviço registado. Obrigado!");
            }}, field("Valor cobrado ao cliente (€)", amount), el("button", {className: "button primary submit", type: "submit"}, "Registar serviço realizado")));
    } else {
        actions.hidden = true;
    }
    renderSummary(view);
}

function renderSummary(view) {
    const r = view.request;
    const panel = $("summary-panel");
    if (r.status !== "concluida") { panel.hidden = true; return; }
    panel.hidden = false;
    panel.replaceChildren(el("h3", {}, "Serviço realizado"),
        el("dl", {className: "data-list", style: "margin:12px 0 0"},
            el("dt", {}, "Concluído em"), el("dd", {}, VP.date(r.completed_at)),
            el("dt", {}, "Valor cobrado"), el("dd", {}, VP.euros(r.final_amount_cents)),
            view.role !== "owner" ? [el("dt", {}, `Comissão (${r.commission_rate_percent}%)`), el("dd", {}, VP.euros(r.commission_estimate_cents))] : null
        ));
}

// --- arranque ---------------------------------------------------------------------------

async function load() {
    const view = await VP.call("get_request", {p_request_id: requestId});
    renderRequest(view);
    if (view.role === "provider") renderProvider(view);
    else renderOwner(view);
}

(async () => {
    try {
        await VP.me();
        if (!requestId) throw new Error("Pedido não indicado.");
        consentTexts = (await SB.rpc("consent_texts", {}, {anonymous: true})).texts;
        await load();
        const params = new URLSearchParams(location.search);
        if (params.has("novo")) {
            const n = Number(params.get("novo"));
            VP.notice(notice, n
                ? `Pedido publicado e enviado a ${n} profissional(is) da zona.`
                : "Pedido publicado. Ainda não há profissionais desta categoria no seu concelho; assim que houver, o pedido chega até eles.", "success");
            history.replaceState(null, "", VP.page.request(requestId));
        }
    } catch (error) {
        VP.notice(notice, error.message);
        $("req-category").textContent = "Pedido indisponível";
    }
})();
