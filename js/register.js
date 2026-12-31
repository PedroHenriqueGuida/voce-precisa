const type = new URLSearchParams(location.search).get("tipo") === "prestador" ? "prestador" : "cliente";
const providerFields = document.getElementById("provider-fields");
const category = document.querySelector('[name="category"]');

if (type === "prestador") {
    document.getElementById("form-title").textContent = "Quero oferecer serviços";
    document.getElementById("form-intro").textContent = "Registe os seus dados profissionais para fazer parte da nossa rede.";
    providerFields.hidden = false;
    category.required = true;
} else {
    document.getElementById("form-title").textContent = "Preciso de um serviço";
    document.getElementById("form-intro").textContent = "Crie o seu cadastro para poder solicitar serviços.";
}

const form = document.getElementById("registration-form");
const notice = document.getElementById("notice");
const button = form.querySelector("button");
const consentBox = form.elements.consent;
const consentText = document.getElementById("consent-text");
const EMAIL = /^[^@\s]+@[^@\s]+\.[^@\s]+$/;
let catalog = null;

function showNotice(message, kind = "error") {
    VP.notice(notice, message, kind);
}

// Catálogo e textos de autorização vêm do banco: o texto mostrado é o que fica gravado.
(async () => {
    try {
        const [cat, consent] = await Promise.all([
            SB.rpc("catalog", {}, {anonymous: true}),
            SB.rpc("consent_texts", {}, {anonymous: true})
        ]);
        catalog = cat;
        const box = document.getElementById("areas");
        for (const name of catalog.municipalities) {
            box.append(VP.el("label", {className: "chip"}, VP.el("input", {type: "checkbox", name: "areas", value: name}), name));
        }
        consentText.textContent = consent.texts[type];
        consentBox.disabled = false;
        button.disabled = false;
    } catch (error) {
        consentText.textContent = "Não foi possível carregar o formulário. Recarregue a página.";
        showNotice(error.message);
    }
})();

// As mesmas verificações do banco, com mensagens claras (o Supabase não
// devolve ao navegador os erros detalhados do cadastro).
function validate(values, areas) {
    const name = values.name.trim();
    if (name.length < 2 || name.length > 120) return "Introduza o seu nome.";
    if (!EMAIL.test(values.email.trim())) return "Introduza um e-mail válido.";
    const phone = values.phone.trim();
    if (phone.length < 6 || phone.length > 40) return "Introduza um telefone válido.";
    if (!values.locality.trim()) return "Introduza a sua localidade.";
    if (type === "prestador") {
        if (!values.category) return "Selecione a categoria do serviço.";
        if (!areas.length) return "Selecione pelo menos um concelho onde trabalha.";
    }
    if (values.password.length < 8) return "A senha deve ter pelo menos 8 caracteres.";
    if (values.password !== values.password_confirm) return "As senhas não coincidem.";
    if (!consentBox.checked) return "A autorização é obrigatória para este cadastro.";
    return null;
}

form.addEventListener("submit", async (event) => {
    event.preventDefault();
    notice.hidden = true;

    const values = Object.fromEntries(new FormData(form).entries());
    const areas = [...form.querySelectorAll('input[name="areas"]:checked')].map((input) => input.value);
    const problem = validate(values, areas);
    if (problem) return showNotice(problem);

    const data = {
        account_type: type,
        name: values.name.trim(),
        phone: values.phone.trim(),
        locality: values.locality.trim(),
        consent: true
    };
    if (type === "prestador") {
        Object.assign(data, {
            category: values.category,
            company: (values.company || "").trim() || null,
            description: (values.description || "").trim() || null,
            areas
        });
    }

    button.disabled = true;
    button.textContent = "A enviar...";
    try {
        const result = await SB.signUp(values.email.trim().toLowerCase(), values.password, data);
        form.reset();
        if (result.session) {
            showNotice("Cadastro concluído! A abrir o seu painel…", "success");
            location.href = VP.page.dashboard;
        } else {
            // O projeto Supabase pede confirmação do e-mail antes do primeiro login.
            showNotice("Conta criada! Enviámos um e-mail de confirmação: abra a ligação que recebeu e depois entre com a sua senha.", "success");
            button.textContent = "Conta criada";
        }
    } catch (error) {
        showNotice(error.message);
        button.disabled = false;
        button.textContent = "Concluir cadastro";
    }
});
