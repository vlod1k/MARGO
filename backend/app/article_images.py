def apply_article_image(article, image):
    if not image.get('image_url') or not image.get('image_attribution'):
        return False
    article.image_url = image['image_url']
    article.attribution = {**(article.attribution or {}), 'image': image['image_attribution']}
    return True
