const TYPE_LABELS = {cliente: "CLIENTE", prestador: "PRESTADOR", admin: "ADMINISTRAÇÃO"};
const FIELDS = [
    ["email", "E-mail"],
    ["phone", "Telefone"],
    ["locality", "Localidade"],
    ["company", "Empresa"],
    ["category", "Categoria"],
    ["description", "Serviços"],
    ["areas", "Concelhos"],
    ["created_at", "Conta criada em"]
];

const list = document.getElementById("account-data");
const logoutButton = document.getElementById("logout");

function formatValue(key, value) {
    if (key === "created_at") return new Date(value).toLocaleString("pt-PT");
    if (Array.isArray(value)) return value.join(", ");
    return value;
}

async function loadAccount() {
    const user = await VP.me();
    document.getElementById("account-type").textContent = TYPE_LABELS[user.account_type] || "A MINHA CONTA";
    document.getElementById("account-name").textContent = user.name;
    for (const [key, label] of FIELDS) {
        if (!user[key] || (Array.isArray(user[key]) && !user[key].length)) continue;
        list.append(VP.el("dt", {}, label), VP.el("dd", {}, formatValue(key, user[key])));
    }
    list.hidden = false;
    logoutButton.hidden = false;
    document.getElementById("to-dashboard").hidden = false;
}

logoutButton.addEventListener("click", async () => {
    logoutButton.disabled = true;
    await SB.signOut();
    location.href = VP.page.home;
});

loadAccount().catch((error) => {
    VP.notice(document.getElementById("notice"), error.message);
});
