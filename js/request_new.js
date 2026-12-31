const form = document.getElementById("request-form");
const notice = document.getElementById("notice");
const button = form.querySelector("button[type=submit]");
const photosInput = form.elements.photos;
const previews = document.getElementById("previews");
const MAX_PHOTOS = 3;
const MAX_BYTES = 5 * 1024 * 1024;
const TYPES = {"image/jpeg": "jpg", "image/png": "png", "image/webp": "webp"};
let me = null;

photosInput.addEventListener("change", () => {
    previews.replaceChildren();
    const files = [...photosInput.files];
    if (files.length > MAX_PHOTOS) {
        VP.notice(notice, "Pode enviar no máximo 3 fotografias.");
        photosInput.value = "";
        return;
    }
    for (const file of files) {
        if (!TYPES[file.type]) {
            VP.notice(notice, "As fotografias têm de ser JPEG, PNG ou WebP.");
            photosInput.value = "";
            previews.replaceChildren();
            return;
        }
        if (file.size > MAX_BYTES) {
            VP.notice(notice, `A fotografia “${file.name}” tem mais de 5 MB.`);
            photosInput.value = "";
            previews.replaceChildren();
            return;
        }
        previews.append(VP.el("img", {src: URL.createObjectURL(file), alt: ""}));
    }
    notice.hidden = true;
});

function randomName() {
    if (crypto.randomUUID) return crypto.randomUUID();
    return [...crypto.getRandomValues(new Uint8Array(16))].map((b) => b.toString(16).padStart(2, "0")).join("");
}

form.addEventListener("submit", async (event) => {
    event.preventDefault();
    notice.hidden = true;
    if (!form.elements.category.value) return VP.notice(notice, "Selecione o tipo de serviço.");
    if (!form.elements.municipality.value) return VP.notice(notice, "Selecione o concelho onde será feito o serviço.");
    if (form.elements.description.value.trim().length < 10) return VP.notice(notice, "Descreva o que precisa (pelo menos 10 caracteres).");
    if (!form.elements.consent.checked) return VP.notice(notice, "A autorização de partilha do telefone é obrigatória para criar a solicitação.");

    button.disabled = true;
    const uploaded = [];
    try {
        // 1. Fotografias para a pasta do cliente no Storage (privada).
        const files = [...photosInput.files];
        for (const [index, file] of files.entries()) {
            button.textContent = `A enviar fotografia ${index + 1} de ${files.length}...`;
            const path = `${me.id}/${randomName()}.${TYPES[file.type]}`;
            await SB.uploadPhoto(path, file);
            uploaded.push(path);
        }
        // 2. O pedido, que liga as fotografias e regista a autorização.
        button.textContent = "A publicar...";
        const result = await VP.call("create_request", {
            p_category: form.elements.category.value,
            p_description: form.elements.description.value,
            p_municipality: form.elements.municipality.value,
            p_area_detail: form.elements.area_detail.value,
            p_consent: true,
            p_photos: uploaded
        });
        location.href = `${VP.page.request(result.id)}&novo=${result.forwarded_to}`;
    } catch (error) {
        await SB.removePhotos(uploaded);  // não deixa fotografias soltas se o pedido falhou
        VP.notice(notice, error.message);
        button.disabled = false;
        button.textContent = "Publicar pedido";
    }
});

(async () => {
    try {
        me = await VP.me();
        if (me.account_type !== "cliente") {
            VP.notice(notice, "Só os clientes podem criar pedidos. Entre com uma conta de cliente.");
            form.hidden = true;
            return;
        }
        const [catalog, consent] = await Promise.all([
            SB.rpc("catalog", {}, {anonymous: true}),
            SB.rpc("consent_texts", {}, {anonymous: true})
        ]);
        for (const c of catalog.categories) form.elements.category.append(VP.el("option", {value: c}, c));
        for (const m of catalog.municipalities) form.elements.municipality.append(VP.el("option", {value: m}, m));
        document.getElementById("consent-text").textContent = consent.texts.pedido;
        form.elements.consent.disabled = false;
        button.disabled = false;
    } catch (error) {
        VP.notice(notice, error.message);
    }
})();
