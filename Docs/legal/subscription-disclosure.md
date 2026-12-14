# Alike Pro Subscription Disclosure Copy

This file is the source of truth for the subscription disclosure shown on the
paywall. The strings below must stay byte-identical to the corresponding entries
in `Packages/Purchases/Sources/PurchasesUI/Resources/Localizable.xcstrings` — the
task 39 split moved them out of the app catalog. When you change one, change both.

`PurchasesUITests/SubscriptionDisclosureTests` asserts that match, in every
shipped language, so a locale that drifts fails the suite rather than App Review.

Product facts come from `Docs/Subscriptions.md` and
`Alike/Configuration/Alike.storekit`.

## What App Review expects

App Store Review Guideline 3.1.2 requires an auto-renewable subscription paywall
to show, before purchase:

| Requirement | Where Alike shows it |
| --- | --- |
| Subscription title | Plan card, from StoreKit `displayName` |
| Duration of a period | Plan card, "Billed yearly" / "Billed monthly" |
| Price, and price per period | Plan card, from StoreKit `displayPrice` |
| Free trial duration and what follows | Disclosure block, second paragraph |
| Auto-renewal and how to cancel | Disclosure block, first and second paragraphs |
| Lifetime: one-time, no renewal | Lifetime card caption and disclosure block, third paragraph (only while the option is shown) |
| Functional Privacy Policy link | Disclosure block link row |
| Functional Terms of Use link | Disclosure block link row |

Prices and plan names always come from StoreKit at runtime so they are correct
per storefront. Never hardcode a price in UI copy.

## Disclosure block

Rendered by `PaywallDisclosure` (`Packages/Purchases/Sources/PurchasesUI/PaywallDisclosure.swift`), shown by `disclosure` in
`Packages/Purchases/Sources/PurchasesUI/SubscriptionPaywallView.swift`.

### Paragraph 1 — renewal and billing

**EN-AU**

> Subscriptions renew automatically unless cancelled at least 24 hours before the end of the current period. Payment is charged to your Apple Account.

**EN-CA**

> Subscriptions renew automatically unless cancelled at least 24 hours before the end of the current period. Payment is charged to your Apple Account.

**PT-PT**

> As subscrições renovam-se automaticamente, a menos que sejam canceladas pelo menos 24 horas antes do fim do período atual. O pagamento é cobrado na tua Conta Apple.

**FR-CA**

> Les abonnements sont renouvelés automatiquement, sauf annulation au moins 24 heures avant la fin de la période en cours. Le paiement est débité de votre compte Apple.

**EN-GB**

> Subscriptions renew automatically unless cancelled at least 24 hours before the end of the current period. Payment is charged to your Apple Account.

**EN**

> Subscriptions renew automatically unless cancelled at least 24 hours before the end of the current period. Payment is charged to your Apple Account.

**UK**

> Підписка поновлюється автоматично, якщо її не скасувати щонайменше за 24 години до завершення поточного періоду. Оплата стягується з вашого облікового запису Apple.

**ES-419**

> Las suscripciones se renuevan automáticamente a menos que se cancelen al menos 24 horas antes de que finalice el periodo actual. El pago se carga a tu cuenta de Apple.

**ES**

> Las suscripciones se renuevan automáticamente a menos que se cancelen al menos 24 horas antes de que finalice el periodo actual. El pago se carga a tu cuenta de Apple.

**PT-BR**

> As assinaturas são renovadas automaticamente, a menos que sejam canceladas pelo menos 24 horas antes do fim do período atual. A cobrança é feita na sua conta Apple.

**DE**

> Abos verlängern sich automatisch, sofern sie nicht mindestens 24 Stunden vor Ende des aktuellen Zeitraums gekündigt werden. Die Zahlung wird über deinen Apple-Account abgerechnet.

**FR**

> Les abonnements sont renouvelés automatiquement, sauf résiliation au moins 24 heures avant la fin de la période en cours. Le paiement est débité de votre compte Apple.

**IT**

> Gli abbonamenti si rinnovano automaticamente se non vengono annullati almeno 24 ore prima della fine del periodo in corso. Il pagamento viene addebitato sul tuo account Apple.

**NL**

> Abonnementen worden automatisch verlengd, tenzij ze minstens 24 uur voor het einde van de huidige periode worden opgezegd. Het bedrag wordt afgeschreven van je Apple Account.

**PL**

> Subskrypcje odnawiają się automatycznie, o ile nie zostaną anulowane co najmniej 24 godziny przed końcem bieżącego okresu. Płatność jest pobierana z Twojego konta Apple.

**TR**

> Abonelikler, mevcut dönemin bitiminden en az 24 saat önce iptal edilmediği sürece otomatik olarak yenilenir. Ödeme Apple Hesabından tahsil edilir.

**ZH-HANT**

> 除非在目前週期結束前至少 24 小時取消，訂閱項目將自動續訂。款項將向你的 Apple 帳戶收取。

**AR**

> تتجدد الاشتراكات تلقائيًا ما لم تُلغَ قبل 24 ساعة على الأقل من نهاية الفترة الحالية. تُخصم قيمة الدفع من حساب Apple الخاص بك.

### Paragraph 2 — trial and cancellation

**EN-AU**

> The yearly plan includes a 7-day free trial for eligible new subscribers. Billing starts when the trial ends unless you cancel at least 24 hours before then. Manage or cancel anytime in iOS Settings.

**EN-CA**

> The yearly plan includes a 7-day free trial for eligible new subscribers. Billing starts when the trial ends unless you cancel at least 24 hours before then. Manage or cancel anytime in iOS Settings.

**PT-PT**

> O plano anual inclui um período experimental gratuito de 7 dias para novos subscritores elegíveis. A faturação começa no fim do período experimental, salvo se cancelares a subscrição pelo menos 24 horas antes. Podes gerir ou cancelar a subscrição a qualquer momento nas Definições do iOS.

**FR-CA**

> Le forfait annuel comprend un essai gratuit de 7 jours pour les nouveaux abonnés admissibles. La facturation commence à la fin de l’essai, sauf si vous annulez l’abonnement au moins 24 heures avant la fin de l’essai. Vous pouvez gérer ou annuler votre abonnement en tout temps dans les Réglages iOS.

**EN-GB**

> The yearly plan includes a 7-day free trial for eligible new subscribers. Billing starts when the trial ends unless you cancel at least 24 hours before then. Manage or cancel anytime in iOS Settings.

**EN**

> The yearly plan includes a 7-day free trial for eligible new subscribers. Billing starts when the trial ends unless you cancel at least 24 hours before then. Manage or cancel anytime in iOS Settings.

**UK**

> Річний план містить 7 днів безкоштовно для нових підписників, які мають на це право. Оплата починається після завершення пробного періоду, якщо ви не скасуєте підписку щонайменше за 24 години до цього. Керувати підпискою або скасувати її можна будь-коли в Налаштуваннях iOS.

**ES-419**

> El plan anual incluye una prueba gratis de 7 días para los nuevos suscriptores que cumplan los requisitos. El cobro comienza cuando termina la prueba, a menos que canceles al menos 24 horas antes. Puedes administrar o cancelar la suscripción cuando quieras en Configuración de iOS.

**ES**

> El plan anual incluye una prueba gratuita de 7 días para los nuevos suscriptores que cumplan los requisitos. El cobro empieza cuando termina la prueba, a menos que canceles al menos 24 horas antes. Puedes gestionar o cancelar la suscripción cuando quieras en Ajustes de iOS.

**PT-BR**

> O plano anual inclui 7 dias de teste grátis para novos assinantes qualificados. A cobrança começa quando o teste termina, a menos que você cancele pelo menos 24 horas antes. Gerencie ou cancele quando quiser nos Ajustes do iOS.

**DE**

> Der Jahresplan enthält eine 7-tägige kostenlose Testphase für berechtigte neue Abonnentinnen und Abonnenten. Die Abrechnung beginnt mit dem Ende der Testphase, sofern du nicht mindestens 24 Stunden vorher kündigst. Du kannst dein Abo jederzeit in den iOS-Einstellungen verwalten oder kündigen.

**FR**

> La formule annuelle comprend un essai gratuit de 7 jours pour les nouveaux abonnés éligibles. La facturation commence à la fin de l’essai, sauf résiliation au moins 24 heures avant. Vous pouvez gérer ou résilier votre abonnement à tout moment dans les Réglages iOS.

**IT**

> Il piano annuale include una prova gratuita di 7 giorni per i nuovi abbonati idonei. La fatturazione inizia al termine della prova, a meno che tu non annulli almeno 24 ore prima. Puoi gestire o annullare l'abbonamento in qualsiasi momento in Impostazioni di iOS.

**NL**

> Het jaarabonnement bevat een gratis proefperiode van 7 dagen voor nieuwe abonnees die daarvoor in aanmerking komen. De facturering begint zodra de proefperiode afloopt, tenzij je minstens 24 uur van tevoren opzegt. Je kunt je abonnement altijd beheren of opzeggen in de iOS-instellingen.

**PL**

> Plan roczny obejmuje 7-dniowy bezpłatny okres próbny dla uprawnionych nowych subskrybentów. Naliczanie opłat zaczyna się po zakończeniu okresu próbnego, chyba że anulujesz subskrypcję co najmniej 24 godziny wcześniej. W Ustawieniach iOS możesz w dowolnym momencie zarządzać subskrypcją lub ją anulować.

**TR**

> Yıllık plan, uygun yeni aboneler için 7 günlük ücretsiz deneme içerir. Deneme bitmeden en az 24 saat önce iptal etmezsen faturalandırma deneme sona erdiğinde başlar. Aboneliğini istediğin zaman iOS Ayarları'ndan yönetebilir veya iptal edebilirsin.

**ZH-HANT**

> 年繳方案為符合資格的新訂閱者提供 7 天免費試用。除非你在試用結束前至少 24 小時取消，否則試用結束時即開始計費。你可以隨時在 iOS「設定」中管理或取消訂閱項目。

**AR**

> تشمل الخطة السنوية تجربة مجانية مدتها 7 أيام للمشتركين الجدد المؤهلين. تبدأ الفوترة عند انتهاء التجربة ما لم تُلغِ الاشتراك قبل انتهائها بـ 24 ساعة على الأقل. يمكنك إدارة الاشتراك أو إلغاؤه في أي وقت من إعدادات iOS.

The phrase "for eligible new subscribers" is load-bearing. Trial eligibility is
decided by StoreKit per subscription group, and a customer who already used the
Alike Pro trial will not get another one. The copy must not promise a trial that
StoreKit will refuse. Every locale above carries the same hedge — "que cumplan los
requisitos", "qualificados", "berechtigte", "éligibles", "idonei", "die daarvoor in
aanmerking komen", "uprawnionych", "uygun", "符合資格的", "الجدد المؤهلين" — and a
translation pass
must not smooth it away.

### Paragraph 3 — lifetime purchase

Shown only while the lifetime option is on the paywall: `PaywallFeatureFlags.showsLifetimeOption`
is on and StoreKit returned `com.alike.app.pro.lifetime`. The lifetime card itself never
says "subscription".

**EN-AU**

> The lifetime option is a one-time purchase. Payment is charged to your Apple Account once and never renews.

**EN-CA**

> The lifetime option is a one-time purchase. Payment is charged to your Apple Account once and never renews.

**PT-PT**

> A opção vitalícia é uma compra única. O pagamento é cobrado uma única vez na tua Conta Apple e nunca é renovado.

**FR-CA**

> L’accès à vie est un achat unique. Le paiement est débité une seule fois de votre compte Apple et n’est jamais renouvelé.

**EN-GB**

> The lifetime option is a one-time purchase. Payment is charged to your Apple Account once and never renews.

**EN**

> The lifetime option is a one-time purchase. Payment is charged to your Apple Account once and never renews.

**UK**

> Довічний доступ — це одноразова покупка. Оплату стягнуть з вашого облікового запису Apple лише один раз. Покупка не поновлюється.

**ES-419**

> La opción de por vida es una compra única. El pago se cobra una sola vez a tu cuenta de Apple y nunca se renueva.

**ES**

> La opción de por vida es una compra única. El pago se carga una sola vez a tu cuenta de Apple y nunca se renueva.

**PT-BR**

> A opção vitalícia é uma compra única. A cobrança é feita uma única vez na sua conta Apple e nunca é renovada.

**DE**

> Der lebenslange Zugang ist ein Einmalkauf. Die Zahlung wird einmalig über deinen Apple-Account abgerechnet. Der Kauf verlängert sich nicht.

**FR**

> L’accès à vie est un achat unique. Le paiement est débité une seule fois de votre compte Apple et n’est jamais renouvelé.

**IT**

> L'opzione a vita è un acquisto una tantum. Il pagamento viene addebitato una sola volta sul tuo account Apple. L'acquisto non si rinnova mai.

**NL**

> De levenslange optie is een eenmalige aankoop. Het bedrag wordt één keer afgeschreven van je Apple Account. De aankoop wordt nooit verlengd.

**PL**

> Opcja dożywotnia to jednorazowy zakup. Płatność zostanie pobrana z Twojego konta Apple tylko raz. Zakup nigdy się nie odnawia.

**TR**

> Ömür boyu seçeneği tek seferlik bir satın almadır. Ödeme Apple Hesabından yalnızca bir kez tahsil edilir ve hiçbir zaman yenilenmez.

**ZH-HANT**

> 終身方案為一次性購買。款項只會向你的 Apple 帳戶收取一次，且不會續訂。

**AR**

> خيار مدى الحياة هو شراء لمرة واحدة. تُخصم قيمة الدفع من حساب Apple الخاص بك مرة واحدة فقط ولا تتجدد أبدًا.

### Link row

| Locale | Privacy Policy | Terms of Use |
| --- | --- | --- |
| `en-AU` | Privacy Policy | Terms of Use |
| `en-CA` | Privacy Policy | Terms of Use |
| `pt-PT` | Política de Privacidade | Termos de Utilização |
| `fr-CA` | Politique de confidentialité | Conditions d’utilisation |
| `en-GB` | Privacy Policy | Terms of Use |
| `en` | Privacy Policy | Terms of Use |
| `uk` | Політика конфіденційності | Умови використання |
| `es-419` | Política de privacidad | Términos de uso |
| `es` | Política de privacidad | Términos de uso |
| `pt-BR` | Política de Privacidade | Termos de Uso |
| `de` | Datenschutzrichtlinie | Nutzungsbedingungen |
| `fr` | Politique de confidentialité | Conditions d’utilisation |
| `it` | Informativa sulla privacy | Termini d'uso |
| `nl` | Privacybeleid | Gebruiksvoorwaarden |
| `pl` | Polityka prywatności | Warunki korzystania |
| `tr` | Gizlilik Politikası | Kullanım Koşulları |
| `zh-Hant` | 隱私權政策 | 使用條款 |
| `ar` | سياسة الخصوصية | شروط الاستخدام |

Destinations are `SubscriptionConfiguration.legalLinks.privacyPolicy` and
`.termsOfUse`. Both point at the same English URLs in every locale. The linked
pages are no longer English-only — the site publishes `en`, `uk`, `de`, `fr`,
`es` and `pt-BR`, with the tier 3 locales landing in task 44 — but the *in-app*
links are a single shared constant and stay
on the English pages, which Review accepts as long as the links work. What does
follow the reader's language is the App Store listing: `localized_url()` in
`tools/prepare_app_store_upload_bundle.py` sends each locale's `privacy_url.txt`
and `support_url.txt` to its own pages.

The two paragraphs above are also the source for the site's own pricing section.
`_data/<locale>.yml` in `alikeapp/alikeapp.github.io` carries them byte-for-byte
under `pricing.disclosure_renewal` and `pricing.disclosure_trial`, so a wording
change here is a three-place change: this file, the catalog, and the site.

`SubscriptionDisclosureTests` pins the catalog against this file. Nothing could
pin the site, because it is a separate repository and neither side's tests can
see both. `tools/check_site_legal_parity.py` closes that gap — it reads the site
checkout next to this one and fails on any locale that has drifted:

```sh
tools/check_site_legal_parity.py --require
```

Use `--require` whenever the answer is meant to gate something. Bare, the tool
skips and exits 0 when the site checkout is absent, which is right for an
incidental local run and wrong for a release step: it would report success
having compared nothing.

Both links are injected once in `RootView` via `.subscriptionLegalLinks(...)`
and read from the environment, so every paywall entry point — Scanner, Details,
and Settings — shows the same URLs. The same values back the Legal section in
Settings.

## Known gap

The plan cards do not show a per-plan trial badge, and
`SubscriptionPlan.configuredTrialDays` is not surfaced in the UI. The disclosure
paragraph covers the requirement in prose, which is compliant, but a badge on
the yearly card would be clearer. Doing it correctly requires plumbing StoreKit's
`isEligibleForIntroOffer` through `StoreKitClient` and `SubscriptionProduct` so
ineligible customers are never shown trial copy.
