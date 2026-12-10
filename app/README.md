# Voter CRM app (Flutter)

Theme: soft glass cards on a pale blue gradient, black pill chips, floating round-button nav, lime and amber accents (`lib/core/theme.dart`). Dark mode swaps the black pills for lime. Follows the phone setting by default; switch in More.

```
lib/core/       theme, API client, English/Hindi strings, shared widgets, pickers
lib/controllers session (login, theme, language)
lib/views/      login, shell (floating nav), home (manager + employee), contacts, complaints,
                tasks, calendar/events, villages & areas, team, directory, performance, reports, more
```

Build: `flutter build apk --release --dart-define=API_URL=https://your-api.example.com`
