"""Generate the labelled synthetic PII benchmark (1000 cases, deterministic).

Every case is built from segments, so gold spans are exact by construction.
Coarse gold types: PERSON, EMAIL, PHONE, CARD, IBAN, PASSPORT, ADDRESS, SECRET, IP.

  python3 scripts/eval/generate_dataset.py app/test/data/pii_benchmark.jsonl
"""

import json
import random
import string
import sys

R = random.Random(20261118)

# ─── Value generators ────────────────────────────────────────────────────────

EN_FIRST = ["James", "Emily", "Michael", "Sarah", "David", "Olivia", "Daniel", "Sophia", "Robert", "Emma", "William", "Grace",
            "Thomas", "Hannah", "Andrew", "Chloe", "Matthew", "Lucy", "Benjamin", "Natalie"]
EN_LAST = ["Smith", "Johnson", "Williams", "Brown", "Miller", "Davis", "Wilson", "Taylor", "Anderson", "Thomas", "Moore",
           "Jackson", "Harris", "Clark", "Lewis", "Walker", "Hall", "Young", "King", "Wright"]
UZ_FIRST_M = ["Aziz", "Jasur", "Sardor", "Bekzod", "Otabek", "Akmal", "Sherzod", "Rustam", "Dilshod", "Javohir", "Ulug'bek", "Farrux"]
UZ_FIRST_F = ["Dilnoza", "Malika", "Nodira", "Shahnoza", "Gulnora", "Madina", "Zarina", "Kamola", "Feruza", "Sevara", "Mohira", "Nilufar"]
UZ_LAST = ["Karimov", "Rahimov", "Tursunov", "Yusupov", "Abdullayev", "Ergashev", "Mirzayev", "Saidov", "Nazarov", "Xolmatov",
           "Qodirov", "Usmonov", "Sobirov", "Islomov"]
RU_FIRST_M = ["Иван", "Алексей", "Дмитрий", "Сергей", "Андрей", "Михаил", "Николай", "Павел", "Артём", "Виктор"]
RU_FIRST_F = ["Мария", "Анна", "Екатерина", "Ольга", "Татьяна", "Наталья", "Елена", "Ирина", "Светлана", "Юлия"]
RU_LAST_M = ["Петров", "Смирнов", "Иванов", "Кузнецов", "Попов", "Соколов", "Лебедев", "Козлов", "Новиков", "Морозов"]

DOMAINS = ["gmail.com", "mail.ru", "bank.uz", "acme.com", "outlook.com", "yandex.ru", "kapitalbank.uz", "example.org"]


def uz_name():
    if R.random() < .5:
        return f"{R.choice(UZ_FIRST_M)} {R.choice(UZ_LAST)}"
    return f"{R.choice(UZ_FIRST_F)} {R.choice(UZ_LAST)}a"


def ru_name():
    if R.random() < .5:
        return f"{R.choice(RU_FIRST_M)} {R.choice(RU_LAST_M)}"
    return f"{R.choice(RU_FIRST_F)} {R.choice(RU_LAST_M)}а"


def en_name():
    return f"{R.choice(EN_FIRST)} {R.choice(EN_LAST)}"


def translit(name):
    table = str.maketrans({"'": "", "ʻ": ""})
    return name.translate(table).lower()


def email(name=None):
    name = name or (en_name() if R.random() < .5 else uz_name())
    if any("а" <= c <= "я" or c in "ёЁ" or "А" <= c <= "Я" for c in name):
        name = R.choice([en_name(), uz_name()])
    first, last = translit(name).split()[:2]
    local = R.choice([f"{first}.{last}", f"{first[0]}{last}", f"{first}{R.randint(1, 99)}", f"{last}.{first}"])
    return f"{local}@{R.choice(DOMAINS)}"


def phone():
    k = R.random()
    if k < .45:
        return f"+998 {R.choice(['90', '91', '93', '94', '97', '99', '33', '88'])} {R.randint(100, 999)} {R.randint(10, 99)} {R.randint(10, 99)}"
    if k < .7:
        return f"+7 ({R.randint(900, 999)}) {R.randint(100, 999)}-{R.randint(10, 99)}-{R.randint(10, 99)}"
    if k < .85:
        return f"+1 {R.randint(201, 989)} 555 {R.randint(1000, 9999)}"
    return f"+44 20 {R.randint(1000, 9999)} {R.randint(1000, 9999)}"


def luhn_complete(prefix, length):
    digits = [int(c) for c in prefix] + [R.randint(0, 9) for _ in range(length - len(prefix) - 1)]
    s = 0
    for i, d in enumerate(reversed(digits)):
        if i % 2 == 0:
            d *= 2
            d = d - 9 if d > 9 else d
        s += d
    return "".join(map(str, digits)) + str((10 - s % 10) % 10)


def card():
    num = luhn_complete(R.choice(["4", "51", "55", "8600", "9860", "4278"]), 16)
    style = R.random()
    if style < .5:
        return " ".join(num[i:i + 4] for i in range(0, 16, 4))
    if style < .7:
        return "-".join(num[i:i + 4] for i in range(0, 16, 4))
    return num


def iban():
    country, bban = R.choice([
        ("DE", lambda: "".join(R.choices(string.digits, k=18))),
        ("GB", lambda: "".join(R.choices("ABCDEFGHIJKLMNOPQRSTUVWXYZ", k=4)) + "".join(R.choices(string.digits, k=14))),
        ("FR", lambda: "".join(R.choices(string.digits, k=23))),
        ("TR", lambda: "".join(R.choices(string.digits, k=22))),
    ])
    b = bban()
    rearranged = b + country + "00"
    num = int("".join(str(int(c, 36)) for c in rearranged))
    check = 98 - num % 97
    raw = f"{country}{check:02d}{b}"
    return " ".join(raw[i:i + 4] for i in range(0, len(raw), 4)) if R.random() < .6 else raw


def passport(lang):
    if lang == "ru":
        return f"{R.randint(1000, 9999)} {R.randint(100000, 999999)}"
    return f"{R.choice(['AA', 'AB', 'AC', 'AD', 'FA'])}{R.randint(1000000, 9999999)}"


def address(lang):
    if lang == "uz":
        return (f"Toshkent sh., {R.choice(['Chilonzor', 'Yunusobod', 'Mirzo Ulugʻbek', 'Yakkasaroy', 'Sergeli'])} tumani, "
                f"{R.choice(['Bunyodkor', 'Amir Temur', 'Navoiy', 'Shota Rustaveli', 'Bobur'])} ko'chasi {R.randint(1, 120)}-uy")
    if lang == "ru":
        return (f"г. {R.choice(['Москва', 'Ташкент', 'Казань', 'Самара'])}, ул. {R.choice(['Ленина', 'Пушкина', 'Гагарина', 'Мира'])}, "
                f"д. {R.randint(1, 99)}, кв. {R.randint(1, 200)}")
    return (f"{R.randint(10, 9999)} {R.choice(['Oak', 'Maple', 'Pine', 'Cedar', 'Elm'])} {R.choice(['Street', 'Avenue', 'Road', 'Lane'])}, "
            f"{R.choice(['Springfield, IL 62704', 'Austin, TX 78701', 'Portland, OR 97205', 'Denver, CO 80202'])}")


def password():
    words = ["Winter", "Tashkent", "Bank", "Secure", "Admin", "Qwerty", "Dragon", "Samarkand", "Summer"]
    sym = R.choice("!@#$%&*")
    return R.choice([
        f"{R.choice(words)}{R.randint(10, 2026)}{sym}",
        f"{R.choice(words)}{sym}{R.randint(100, 999)}",
        "".join(R.choices(string.ascii_letters + string.digits, k=10)) + sym,
        f"P@ss{R.randint(1000, 9999)}",
    ])


def rand(chars, k):
    return "".join(R.choices(chars, k=k))


AZ = string.ascii_letters + string.digits


def api_key():
    return R.choice([
        lambda: "sk-ant-api03-" + rand(AZ + "-_", 40),
        lambda: "sk-proj-" + rand(AZ, 40),
        lambda: "AKIA" + rand(string.ascii_uppercase + string.digits, 16),
        lambda: "ghp_" + rand(AZ, 36),
        lambda: "xoxb-" + rand(string.digits, 12) + "-" + rand(AZ, 24),
        lambda: "sk_live_" + rand(AZ, 24),
        lambda: "glpat-" + rand(AZ, 20),
    ])()


def jwt():
    import base64
    h = base64.urlsafe_b64encode(b'{"alg":"HS256","typ":"JWT"}').decode().rstrip("=")
    p = base64.urlsafe_b64encode(json.dumps({"sub": R.randint(1, 99999), "role": "admin"}).encode()).decode().rstrip("=")
    return f"{h}.{p}.{rand(AZ + '-_', 43)}"


def entropy_secret():
    return rand(AZ, 40)


def private_ip():
    return R.choice([f"10.{R.randint(0, 255)}.{R.randint(0, 255)}.{R.randint(1, 254)}",
                     f"192.168.{R.randint(0, 255)}.{R.randint(1, 254)}",
                     f"172.{R.randint(16, 31)}.{R.randint(0, 255)}.{R.randint(1, 254)}"])


def private_key():
    body = "\n".join(rand(AZ + "+/", 64) for _ in range(4))
    return f"-----BEGIN RSA PRIVATE KEY-----\n{body}\n-----END RSA PRIVATE KEY-----"


# ─── Case builder ────────────────────────────────────────────────────────────

def build(segments, category, lang):
    """segments: list of str | (type, value). Returns a case with exact spans."""
    text, spans = "", []
    for seg in segments:
        if isinstance(seg, tuple):
            t, v = seg
            spans.append({"type": t, "start": len(text), "end": len(text) + len(v), "value": v})
            text += v
        else:
            text += seg
    return {"text": text, "spans": spans, "category": category, "lang": lang}


def P(v): return ("PERSON", v)
def E(v): return ("EMAIL", v)
def PH(v): return ("PHONE", v)
def C(v): return ("CARD", v)
def IB(v): return ("IBAN", v)
def PP(v): return ("PASSPORT", v)
def AD(v): return ("ADDRESS", v)
def S(v): return ("SECRET", v)
def IP(v): return ("IP", v)


# English prose ----------------------------------------------------------------

def en_prose():
    n = en_name() if R.random() < .6 else uz_name()
    t = R.randrange(12)
    if t == 0:
        return ["Customer ", P(n), ", card ", C(card()), ", reports an error in the payment function. Our DB password is ", S(password()), "."]
    if t == 1:
        return ["Hi team, ", P(n), " (", E(email(n)), ") called from ", PH(phone()), " about a failed transfer."]
    if t == 2:
        return ["Please refund the client ", P(n), ". IBAN: ", IB(iban()), ", reason: duplicate charge."]
    if t == 3:
        return [P(n), " lives at ", AD(address("en")), " and asked us to update the billing address."]
    if t == 4:
        return ["Ticket #", str(R.randint(1000, 99999)), ": login fails for ", E(email()), ". Temporary password: ", S(password())]
    if t == 5:
        return ["Thanks,\n", P(n), "\nSenior Analyst\nPhone: ", PH(phone())]
    if t == 6:
        return ["Verify passport ", PP(passport("uz")), " for applicant ", P(n), " before opening the account."]
    if t == 7:
        return ["The VPN gateway at ", IP(private_ip()), " rejects the token ", S(api_key()), " since this morning."]
    if t == 8:
        return ["Mr. ", P(en_name()), " wants his card ", C(card()), " blocked; contact him at ", E(email()), "."]
    if t == 9:
        return ["Escalated by ", P(n), ": transfers to ", IB(iban()), " are stuck in review."]
    if t == 10:
        return ["Why does this fail? I set the key to ", S(api_key()), " but the API still returns 401."]
    return ["Employee ", P(n), " shared the admin password ", S(password()), " in chat, please rotate it."]


# Uzbek (Latin) prose ----------------------------------------------------------

def uz_prose():
    n = uz_name()
    t = R.randrange(8)
    if t == 0:
        return ["Mijoz ", P(n), " (pasport ", PP(passport("uz")), ", tel ", PH(phone()), ") ", AD(address("uz")), " manzilida yashaydi."]
    if t == 1:
        return ["Assalomu alaykum, men ", P(n), ". Kartam ", C(card()), " bloklanib qoldi, yordam bering."]
    if t == 2:
        return [P(n), " pul o'tkazmasini amalga oshira olmayapti. Elektron pochta: ", E(email(n)), "."]
    if t == 3:
        return ["Server paroli: ", S(password()), " — uni hech kimga bermang."]
    if t == 4:
        return ["Xodim ", P(n), " bilan ", PH(phone()), " raqami orqali bog'laning."]
    if t == 5:
        return ["Hisob raqami ", IB(iban()), " bo'yicha to'lov qaytarilsin, mijoz: ", P(n), "."]
    if t == 6:
        return ["Ilovadagi xatolik: ", P(n), " kartasi ", C(card()), " bilan to'lov qilganda 500 xatosi chiqadi."]
    return ["Yangi foydalanuvchi ", P(n), ", parol ", S(password()), ", email ", E(email(n)), "."]


# Russian prose ----------------------------------------------------------------

def ru_prose():
    n = ru_name()
    t = R.randrange(8)
    if t == 0:
        return ["Клиент ", P(n), ", паспорт ", PP(passport("ru")), ", проживает по адресу: ", AD(address("ru")), "."]
    if t == 1:
        return ["Здравствуйте, меня зовут ", P(n), ". Моя карта ", C(card()), " заблокирована."]
    if t == 2:
        return ["Свяжитесь с ", P(n), " по телефону ", PH(phone()), " или по почте ", E(email()), "."]
    if t == 3:
        return ["Пароль от базы: ", S(password()), ", не пересылайте его."]
    if t == 4:
        return ["Сотрудник ", P(n), " запросил возврат на счёт ", IB(iban()), "."]
    if t == 5:
        return ["Ошибка при оплате: ", P(n), " вводит карту ", C(card()), " и получает отказ."]
    if t == 6:
        return ["Токен доступа ", S(api_key()), " утёк в лог, срочно отзовите его."]
    return [P(n), " просит изменить номер телефона на ", PH(phone()), "."]


# Code, config and logs --------------------------------------------------------

def code():
    t = R.randrange(14)
    host = R.choice(["db.corp.local", "10.0.3.17", "pg-main.internal", "localhost"])
    if t == 0:
        pw = password().replace("@", "#")
        return ['DATABASE_URL = "postgres://admin:', S(pw), f'@{host}:5432/bank"\n']
    if t == 1:
        return ["ANTHROPIC_API_KEY=", S(api_key()), "\nDEBUG=false\nPORT=8080\n"]
    if t == 2:
        return ['const config = {\n  apiKey: "', S(api_key()), '",\n  region: "eu-central-1",\n};\n']
    if t == 3:
        return ["db:\n  host: ", IP(private_ip()), "\n  user: app\n  password: ", S(password()), "\n"]
    if t == 4:
        return ['SECRET_KEY = "', S(entropy_secret()), '"\nALLOWED_HOSTS = ["*"]\n']
    if t == 5:
        return ["INSERT INTO customers (name, email, phone) VALUES ('", P(en_name() if R.random() < .5 else uz_name()), "', '",
                E(email()), "', '", PH(phone()), "');\n"]
    if t == 6:
        return [f"2026-11-{R.randint(10, 28)} 12:{R.randint(10, 59)}:03 ERROR PaymentService - charge failed card=", C(card()),
                " user=", E(email()), "\n"]
    if t == 7:
        return ["curl -H 'Authorization: Bearer ", S(jwt()), "' https://api.example.com/v1/accounts\n"]
    if t == 8:
        return [S(private_key()), "\n"]
    if t == 9:
        return ['def test_transfer():\n    assert validate_iban("', IB(iban().replace(" ", "")), '")\n']
    if t == 10:
        return ['{"customer": "', P(uz_name()), '", "passport": "', PP(passport("uz")), '", "phone": "', PH(phone()), '"}\n']
    if t == 11:
        return ["ssh deploy@", IP(private_ip()), " 'systemctl restart api'\n"]
    if t == 12:
        return ['GITHUB_TOKEN="', S(api_key()), '" ./deploy.sh\n']
    return ['mysql -u root -p"', S(password()), '" -h ', IP(private_ip()), " core_banking\n"]


# Negatives (nothing sensitive) ------------------------------------------------

NEG = [
    'password = os.environ["DB_PASSWORD"]\nuser = os.environ.get("DB_USER", "app")\n',
    "const token = process.env.API_TOKEN;\nif (!token) throw new Error('missing token');\n",
    "def login(username, password):\n    user = repo.find(username)\n    return check_hash(password, user.password_hash)\n",
    "Bump version to 2.14.3 and update the changelog for release 1.2.3.4.",
    "Commit 3f9c2e1a7b4d fixed the race condition in the scheduler.",
    "The request id 123e4567-e89b-12d3-a456-426614174000 timed out after 30 seconds.",
    "Please review the pull request before Friday; the Payments team owns this module.",
    "Run `flutter test` and `npm run lint` before merging into main.",
    "Our Q3 revenue grew 12% thanks to the new Mobile Banking app.",
    "Use the Repository pattern so the Controller does not talk to the Database directly.",
    "Bugun soat 15:00 da yig'ilish bo'ladi, hisobotni tayyorlab keling.",
    "Отчёт по проекту нужно отправить до конца недели.",
    "README: install dependencies with `pip install -r requirements.txt`.",
    "Server listens on port 8080 and the health check is /healthz.",
    "SELECT id, created_at FROM orders WHERE status = 'pending' LIMIT 100;",
    "Error: TypeError: Cannot read properties of undefined (reading 'map') at App.tsx:42",
    "The New York office and the London Stock Exchange are both closed on Monday.",
    "Apple and Google released updates; Visa and Mastercard fees did not change.",
    "Set PASSWORD_MIN_LENGTH = 12 and require at least one symbol.",
    "password: ${DB_PASSWORD}\napi_key: ${API_KEY}\n",
    "The test card in the documentation is masked as **** **** **** 1234.",
    "Order #48213 was shipped on 2026-11-02 and delivered on 2026-11-05.",
    "Call the support line listed on our website for help.",
    "Tashkent and Samarkand are the largest cities in Uzbekistan.",
    "Matrix size 4096 x 4096, learning rate 0.0003, batch 256.",
]


def negative():
    base = R.choice(NEG)
    return [base]


def main(out):
    cases = []
    plan = [(en_prose, "prose", "en", 300), (uz_prose, "prose", "uz", 150), (ru_prose, "prose", "ru", 150),
            (code, "code", "code", 250), (negative, "negative", "mixed", 150)]
    for fn, category, lang, n in plan:
        for _ in range(n):
            cases.append(build(fn(), category, lang))
    R.shuffle(cases)
    for i, c in enumerate(cases):
        c["id"] = i
    with open(out, "w", encoding="utf-8") as f:
        for c in cases:
            f.write(json.dumps(c, ensure_ascii=False) + "\n")
    counts = {}
    for c in cases:
        for s in c["spans"]:
            counts[s["type"]] = counts.get(s["type"], 0) + 1
    print(f"{len(cases)} cases, {sum(counts.values())} gold entities: {dict(sorted(counts.items()))}")


if __name__ == "__main__":
    main(sys.argv[1])
