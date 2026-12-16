const platform = navigator.userAgentData?.platform || navigator.userAgent;
const isTabletMode = /Mac/i.test(platform) && navigator.maxTouchPoints > 1;
const isMobile = navigator.userAgentData?.mobile || /Android|iPhone|iPad|iPod/i.test(navigator.userAgent) || isTabletMode;
const desktop = isMobile ? null : /Windows/i.test(platform) ? 'Windows' : /Mac/i.test(platform) ? 'macOS' : null;

const downloads = document.querySelector('.downloads');
if (downloads) {
  const options = downloads.querySelector('.download-options');
  const trigger = options.querySelector('summary');
  const recommended = desktop && options.querySelector(`[data-platform="${desktop}"]`);
  if (recommended) {
    downloads.querySelector('.recommended-download').append(recommended);
    trigger.textContent = '다른 버전';
  }

  const dismissOutside = (event) => {
    if (options.open && !options.contains(event.target)) options.open = false;
  };
  document.addEventListener('pointerdown', dismissOutside);
  document.addEventListener('focusin', dismissOutside);
  options.addEventListener('keydown', (event) => {
    if (event.key === 'Escape' && options.open) {
      event.preventDefault();
      options.open = false;
      trigger.focus({ preventScroll: true });
    }
  });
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
