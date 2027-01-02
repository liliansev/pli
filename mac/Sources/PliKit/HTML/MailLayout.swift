extension Reader {
    /// Mesure commune aux deux lecteurs, dans le monde isolé de WebKit.
    /// Les marges du body disparaissent à la mise à l'échelle. Mesurer le texte
    /// après cette remise à zéro, sinon la marge qu'on vient d'enlever compte encore.
    /// Dès le premier affichage, une image tardive ne doit plus changer la
    /// largeur du texte. Une rotation ou un redimensionnement relance le calcul.
    public static func mailLayout(sides: String = "") -> String {
        """
        const viewport = root.clientWidth;
        if (!viewport) return 0;
        let zoom = globalThis.pliLayout?.zoom;
        if (globalThis.pliLayout?.width !== viewport) {
            \(sides.isEmpty ? "" : "for (const name of ['width', 'max-width']) body.style.removeProperty(name);")
            body.style.setProperty('margin', '0', 'important');
            body.style.setProperty('padding', '0', 'important');
            body.style.setProperty('box-sizing', 'border-box', 'important');
            body.style.zoom = 1;
            const natural = Math.max(body.scrollWidth, root.scrollWidth, viewport);
            zoom = viewport / natural;
            {
                const range = document.createRange(), walker = document.createTreeWalker(body, NodeFilter.SHOW_TEXT);
                const paper = getComputedStyle(body).backgroundColor;
                let side = Infinity, above = Infinity;
                for (let node, left = 1500; left-- && (node = walker.nextNode());) {
                    if (!node.data.trim()) continue;
                    const style = getComputedStyle(node.parentElement);
                    if (style.visibility === 'hidden' || style.opacity === '0' || style.color === paper || parseFloat(style.fontSize) < 4) continue;
                    range.selectNodeContents(node);
                    const box = range.getBoundingClientRect();
                    if (box.width <= 3 || box.height <= 3) continue;
                    side = Math.min(side, box.left, natural - box.right);
                    above = Math.min(above, box.top);
                    if (side <= 0 && above < inset) break;
                }
                // Laisser les bandeaux et les tableaux déjà aérés occuper toute la carte.
                const narrow = side * zoom < inset - .5;
                if (narrow && natural > viewport) zoom = Math.max(1, viewport - 2 * inset) / natural;
                const gap = Math.ceil(inset / zoom);
                const x = narrow ? gap : 0, y = above * zoom < inset - .5 ? gap : 0;
                if (x || y) {
                    body.style.setProperty('padding', `${y}px ${x}px ${x}px`, 'important');
                    zoom = Math.min(zoom, viewport / Math.max(body.scrollWidth, root.scrollWidth));
                }
            }
            body.style.zoom = zoom;
            \(sides)
        }
        """
    }

    /// Ne retenir que les dimensions d'une page prête à être affichée.
    public static let keepLayout = "globalThis.pliLayout = {width: viewport, zoom};"

    /// Une image sous le début du texte ou dont la taille est connue ne retient
    /// jamais la lecture. Sans texte, laisser une courte chance à l'image d'arriver.
    public static let waitForPictures = """
        if (!late && [...document.images].some(img => {
            if (img.complete && !img.src.includes('#pli-')) return false;
            const rect = img.getBoundingClientRect();
            if (rect.top >= firstText || getComputedStyle(img).display === 'none') return false;
            return !Number.isFinite(firstText) || !(rect.height > 0 && img.hasAttribute('height'));
        })) return 0;
        """
}
