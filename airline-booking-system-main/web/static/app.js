const list = document.getElementById("airports");

if (list) {
    fetch("/api/airports")
        .then((response) => response.json())
        .then((airports) => {
            for (const a of airports) {
                list.innerHTML += `<option value="${a.airport_code}">${a.city}, ${a.country}</option>`;
            }
        });
}
