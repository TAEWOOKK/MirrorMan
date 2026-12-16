const platform = navigator.userAgentData?.platform || navigator.userAgent;
const isMobile = /Android|iPhone|iPad/i.test(navigator.userAgent);
const desktop = isMobile ? null : /Windows/i.test(platform) ? 'Windows' : /Mac/i.test(platform) ? 'macOS' : null;

if (desktop) {
  document.documentElement.dataset.desktop = desktop;
  for (const group of document.querySelectorAll('.downloads, .platform-notes')) {
    const match = group.querySelector('[data-platform="' + desktop + '"]');
    if (match) group.prepend(match);
  }
}

const motionAllowed = !matchMedia('(prefers-reduced-motion: reduce)').matches;

if (motionAllowed && 'IntersectionObserver' in window) {
  const observer = new IntersectionObserver((entries) => {
    for (const { target, isIntersecting } of entries) {
      if (!isIntersecting) continue;
      target.classList.add('is-visible');
      observer.unobserve(target);
    }
  }, { threshold: 0.12 });

  for (const section of document.querySelectorAll('[data-reveal]')) {
    section.classList.add('motion-ready');
    observer.observe(section);
  }
}
