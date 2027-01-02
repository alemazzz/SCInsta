# Scarica profilo

Apri un profilo e tocca **Scarica profilo** in basso a destra. Se la versione di Instagram non espone il nome, inseriscilo senza @. Al primo uso scegli una cartella nell’app File, preferibilmente su iPhone. SCInsta ne ricorda la posizione finché iOS consente di accedervi.

La vista web di Instagram può richiedere un accesso separato. Verifica di usare l’account desiderato e tocca **Riprova** dopo l’accesso. Sono disponibili solo i contenuti restituiti da Instagram a quell’account. Usa la funzione per contenuti che hai il permesso di salvare.

Tieni aperta la schermata. **Chiudi** interrompe il download. I file già completati restano nella cartella scelta, sotto SCInsta/nomeutente.

- Profilo contiene l’avatar.
- Evidenze contiene una cartella per raccolta con copertina, foto e video.
- Post contiene foto e video del feed del profilo, con un file per elemento dei caroselli. I reel presenti solo nella scheda Reel non vengono cercati separatamente.

Un nuovo tentativo ripercorre il profilo e salta i nomi già presenti. Per aggiornare avatar e copertine cambiati, sposta prima i file precedenti. In caso di limite di Instagram attendi prima di riprovare. Le interfacce web possono cambiare e una risposta parziale può sfuggire ai controlli.

## Verifiche

Eseguire `node --test tests/archive.test.js` dalla radice. I test usano dati simulati. Il Makefile include automaticamente il nuovo file Logos e collega WebKit.

Su iPhone verificare il nome mostrato, la scelta della cartella e il secondo avvio. Provare un profilo di test con più pagine, due raccolte omonime, un carosello misto e una copertina personalizzata. Confrontare i file con gli originali, aprire un video e verificare interruzione, ripresa e comportamento senza accesso. Controllare anche che il pulsante sparisca uscendo dal profilo.
