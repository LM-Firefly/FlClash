import { registerHooks } from 'node:module';

const kits = /^@kit\.(\w+)$/;

// ArkTS imports carry no extension, which Node asks for, and `.ets` is TypeScript to it.
registerHooks({
  resolve(specifier, context, next) {
    const kit = kits.exec(specifier);
    if (kit !== null) {
      return next(new URL(`./kit/${kit[1]}.ts`, import.meta.url).href, context);
    }
    return next(/^\.\.?\//.test(specifier) && !/\.\w+$/.test(specifier) ? `${specifier}.ts` : specifier, context);
  },
  load: (url, context, next) =>
    next(url, url.endsWith('.ets') ? { ...context, format: 'module-typescript' } : context),
});
