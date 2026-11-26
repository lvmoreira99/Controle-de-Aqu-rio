-- Preserve existing subscriptions and the historical function, but stop dispatching push.
DROP TRIGGER IF EXISTS notificacoes_dispatch_push ON public.notificacoes;
